-- Settings > Tooltips reads clearer: the Lines note says what On, Shift or Alt and Off do, the hint check no longer names
-- Shift, the runner-up, Bags and Crates lines have shorter labels; on a bag tooltip the cheapest bag says "Cheapest now" and
-- another bag is "Cheaper: ...".
local BAG, CHEAPER_BAG = 14046, 4041

local post
local function hoverItem(P, id, shift)
  P.press(shift and "hold Shift" or "release Shift", P.PG.setMods, shift and true or false, false, false)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
  end)
end

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end

local function rowWith(P, text)
  for _, r in ipairs(rows(P)) do if r:find(text, 1, true) then return r end end
end

local function rowStarting(P, label)
  for _, r in ipairs(rows(P)) do if r:sub(1, #label) == label then return r end end
end

local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

local function reach(P, page, f)
  if onScreen(P, f) then return true end
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = page.scroll:GetVerticalScroll()
      P.wheel(page.scroll, delta)
      if onScreen(P, f) then return true end
      if page.scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view")
  return false
end


local function plain(P, f) return P.Ids.plain(f:GetText() or "") end

-- A font string with this text anywhere under the frame, scrolled into view or not.
local function textIn(P, frame, text)
  for _, r in ipairs({ frame:GetRegions() }) do
    if r:GetObjectType() == "FontString" and plain(P, r) == text then return r end
  end
  for _, c in ipairs({ frame:GetChildren() }) do
    local found = textIn(P, c, text)
    if found then return found end
  end
end

return {
  name = "fal-510-tooltip-texts",
  title = "A player reads the Tooltips settings texts and the Cheapest now / Cheaper: wording on a bag's tooltip",
  covers = { "fal-510-tooltip-texts" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T, H, B = A.Tooltip, A.History, A.BagSlots

    P.step("the Lines note lists On, Shift or Alt and Off")
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.tooltips)
    local function squash(s) return (P.Ids.plain(s or ""):gsub("%s+", " ")) end
    local function shown(text)
      local function walk(f)
        for _, r in ipairs({ f:GetRegions() }) do
          if r:GetObjectType() == "FontString" and r:IsVisible() and squash(r:GetText()):find(text, 1, true) then return r end
        end
        for _, c in ipairs({ f:GetChildren() }) do
          local found = walk(c)
          if found then return found end
        end
      end
      return walk(page.scroll)
    end
    local note = shown("On: every time.")
    P.expect(note, "the Lines note starts with On: every time.")
    local n = squash(note:GetText())
    P.expect(n:find("Shift or Alt: only while you hold that key.", 1, true) and n:find("Off: never.", 1, true), "it also says what Shift or Alt and Off do", n)
    P.expect(not n:find("Always", 1, true), "the mode is not called Always any more", n)

    P.step("the hint check does not name a key")
    local hint = shown("Show the \"Hold <key> for more\" hint")
    P.expect(hint, "the check reads Show the \"Hold <key> for more\" hint")
    P.expect(not squash(hint:GetText()):find("Shift", 1, true), "it no longer names Shift", squash(hint:GetText()))

    P.step("the runner-up, Bags and Crates labels are short")
    local labels = {
      runnerUp = "Verdict runner-up and its margin",
      bagSlot = "Bags: price a slot and the cheapest bag",
      crate = "Crates and writs: cheapest fill, gold per Favor or rep",
    }
    for key, text in pairs(labels) do
      local fs = shown(text)
      P.expect(fs, "the " .. key .. " row reads " .. text)
      if fs then
        local lay = P.PG.textLayout(fs, fs:GetWidth())
        P.expect(not lay.cut, text .. " is not cut off")
        P.expect(not squash(fs:GetText()):find("%(WoW: Forever%)") and not squash(fs:GetText()):find("slots, price", 1, true), text .. " has no leftover words")
      end
    end
    P.look("Settings > Tooltips with the new texts")

    P.step("a bag tooltip: the cheapest bag says Cheapest now, another bag says Cheaper:")
    local settings = P.db().settings
    settings.sniperMaxAgeDays = 0
    A.Tooltip.Config().lines.bagSlot = "shift" -- the bag row is off by default
    P.game("two bags are offered on the AH, both with their slot counts known", function()
      H.AuctionAge = function() return 1 end
      H.Keys = function()
        local i, offers = 0, { tostring(BAG), tostring(CHEAPER_BAG) }
        return function() i = i + 1; return offers[i] end
      end
      C_TooltipInfo = { GetItemByID = function(id)
        return { lines = { { leftText = (id == CHEAPER_BAG and "12" or "14") .. " Slot Bag" } } }
      end }
    end)
    local function bagRow(id, slots)
      P.press("hold Shift", P.PG.setMods, true, false, false)
      P.game("the game shows the bag's tooltip", function()
        GameTooltip.IsForbidden = function() return false end
        if not post then
          local processor, enums = TooltipDataProcessor, Enum
          TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
          Enum = { TooltipDataType = { Item = 0 } }
          A.Tooltip.Install()
          TooltipDataProcessor, Enum = processor, enums
        end
        local tip = GameTooltip
        P.PG.fire(tip, "OnTooltipCleared")
        tip:Hide()
        tip:SetOwner(UIParent, "ANCHOR_RIGHT")
        local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)), lines = { { leftText = slots .. " Slot Bag" } } }
        tip:SetHyperlink(data.hyperlink)
        tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
        post(tip, data)
        P.PG.fire(tip, "OnTooltipCleared")
        A.Tooltip.Process(tip, data)
      end)
      return rowStarting(P, "Bag")
    end
    P.game("a price pass for the bags", H.Bump)
    P.wait(B.TTL + 1)
    local row = bagRow(BAG, 14)
    P.expect(row and row:find("14 slots", 1, true) and row:find("a slot", 1, true), "the bag row names its slots and price a slot", row)
    P.expect(row and row:find("Cheaper: " .. C_Item.GetItemNameByID(CHEAPER_BAG), 1, true) and not row:find("Cheapest now", 1, true),
      "the dearer bag points at the cheaper one: Cheaper: <name> <price> a slot", row)
    row = bagRow(CHEAPER_BAG, 12)
    P.expect(row and row:find("12 slots", 1, true) and row:find("Cheapest now", 1, true) and not row:find("Cheaper:", 1, true),
      "the cheapest bag says Cheapest now", row)
  end,
}
