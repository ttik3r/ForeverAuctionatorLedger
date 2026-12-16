-- The Tooltip Editor reads clearly: its help says a click cycles On, Shift, Alt and Off, the hint row does not name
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

return {
  name = "fal-510-tooltip-texts",
  title = "A player reads the Tooltips settings texts and the Cheapest now / Cheaper: wording on a bag's tooltip",
  covers = { "fal-510-tooltip-texts" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T, H, B = A.Tooltip, A.History, A.BagSlots

    P.step("the Tooltip Editor's help lists On, Shift, Alt and Off")
    local TE = P.tipEditor()
    if not TE then return end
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
      return walk(TE.Frame())
    end
    local note = shown("Click a line to cycle On, Shift, Alt, Off.")
    P.expect(note, "the editor's help says a click cycles On, Shift, Alt, Off")
    P.expect(note and not squash(note:GetText()):find("Always", 1, true), "the mode is not called Always", note and note:GetText())

    P.step("the hint row does not name a key")
    local hint = TE.Extras().hint
    P.expect(hint and squash(hint.label:GetText()) == "Hold-key hint", "the row reads Hold-key hint", hint and hint.label:GetText())
    P.expect(hint and not squash(hint.label:GetText()):find("Shift", 1, true), "it does not name Shift")

    P.step("the runner-up, Bags and Crates labels are short")
    P.press("list every line", TE.SetOnlyItem, false)
    local labels = { runnerUp = "Runner-up", bagSlot = "Bag price", crate = "Crates and writs" }
    for key, text in pairs(labels) do
      local r = TE.Rows()[key]
      local got = r and squash(r.label:GetText())
      P.expect(got and got:find(text, 1, true), "the " .. key .. " row reads " .. text, got)
      P.expect(got and #got <= 24, text .. " is short", got)
    end
    P.look("the Tooltip Editor with the new texts")
    P.press("close the Tooltip Editor", TE.Close)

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
