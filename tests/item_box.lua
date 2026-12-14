-- Item boxes (UI/Common.lua): UI.ItemIDFromText always gives a positive item id or nil and why, and UI.ItemBox boxes
-- take a shift-clicked item (a link or an id) only while one of them has focus. Loaded by tests/run.lua.
return function(A, eq)
  local UI = A.UI
  local origItem, origSearch = rawget(_G, "C_Item"), A.Market.Search

  -- ## What a typed name resolves to
  local api
  C_Item = { GetItemIDForItemInfo = function() return api end }
  for _, v in ipairs({ 0, -1, 0.5, "6289" }) do
    api = v
    local id, why = UI.ItemIDFromText("Longjaw Mud Snapper")
    eq(id, nil, "a client answer of " .. tostring(v) .. " is no item id")
    eq(type(why), "string", "and the box says why")
  end
  api = 6289
  eq(UI.ItemIDFromText("Longjaw Mud Snapper"), 6289, "the client's item id for a name")
  api = nil
  eq(UI.ItemIDFromText("0"), nil, "item 0 is no item")
  eq(UI.ItemIDFromText("item:0"), nil, "an item:0 text is no item")
  eq(UI.ItemIDFromText("|cff9d9d9d|Hitem:0::::::::|h[Nothing]|h|r"), nil, "an item:0 link is no item")
  eq(UI.ItemIDFromText("2589"), 2589, "a typed id")
  eq(UI.ItemIDFromText("|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r"), 2589, "a link")
  A.Market.Search = function() return { { itemID = 0, displayName = "Longjaw Mud Snapper" }, { displayName = "Longjaw" },
    { itemID = 6289, displayName = "Longjaw Mud Snapper" } } end
  eq(UI.ItemIDFromText("longjaw mud snapper"), 6289, "the Market search skips a hit without a real item id")
  A.Market.Search = function() return { { itemID = "6289", displayName = "Longjaw" }, { itemID = 6290, displayName = "Longjaw Roe" } } end
  eq(UI.ItemIDFromText("longjaw"), 6290, "the Market search skips an id that is no number")
  A.Market.Search = origSearch
  C_Item = origItem

  -- ## Boxes take an item only with focus
  local focus, got = nil, {}
  local function box(name)
    local e = { HasFocus = function(self) return focus == self end }
    UI.ItemBox(e, function(id, link) got[#got + 1] = name .. ":" .. id .. ":" .. tostring(link) end)
    return e
  end
  local a, b = box("a"), box("b")
  local link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r"
  eq(UI.TakeItem(link), false, "no box has focus: nothing takes it")
  eq(#got, 0, "and no box was called")
  focus = b
  eq(UI.TakeItem(link), true, "the focused box takes a link")
  eq(got[1], "b:2589:" .. link, "with its id and its link")
  eq(UI.TakeItem(6289), true, "an item id from one of our rows")
  eq(got[2], "b:6289:nil", "has an id and no link")
  eq(UI.TakeItem("item:2592"), true, "a bare item link")
  eq(got[3], "b:2592:nil", "has an id and no link either")
  eq(UI.TakeItem("|cff71d5ff|Hspell:2550|h[Cooking]|h|r"), false, "a spell link is not an item")
  eq(UI.TakeItem(nil), false, "nothing is not an item")
  eq(UI.TakeItem("item:0"), false, "item 0 is not an item")
  eq(UI.TakeItem(0), false, "id 0 is not an item")
  eq(#got, 3, "a refused item calls no box")
  focus = a
  eq(UI.TakeItem(link), true, "the other box takes it while it has the focus")
  eq(got[4], "a:2589:" .. link, "the box that has the focus is the one called")
  focus = nil
end
