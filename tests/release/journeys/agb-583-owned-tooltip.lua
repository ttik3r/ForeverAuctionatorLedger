-- Item tooltips: the Owned block. With the line On, an item held by several characters shows a grey "Owned" header with the
-- total, then a row for each character (class icon, name in its class colour, an icon and count for each place with units:
-- bags, bank, mail, on the AH; the character's total on the right), the character you play first. A place or a character
-- with none is not shown. The line waits for Alt when it is on Alt, and is gone when it is Off.
local LINEN = 2589

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
local function hoverItem(P, id, alt)
  P.press(alt and "hold Alt" or "release Alt", P.PG.setMods, false, false, alt and true or false)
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

-- The Owned block as the player reads it: one string per row, each icon a word in brackets, colours dropped.
local WORD = { Bag_10_Blue = "[bags]", Box_02 = "[bank]", Letter_15 = "[mail]", Auctioneer = "[ah]", Classes = "[class]" }
local function bare(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function ownedRows()
  local out, on = {}, false
  for _, ln in ipairs(GameTooltip._lines or {}) do
    local text = bare(ln.text:gsub("|T(.-)|t", function(spec)
      for key, word in pairs(WORD) do if spec:find(key, 1, true) then return word end end
      return "[?]"
    end))
    if text:find("^Owned") then on = true elseif on and not text:find("^    ") then break end
    if on then out[#out + 1] = text .. " | " .. bare(ln.right) end
  end
  return out
end

return {
  name = "agb-583-owned-tooltip",
  title = "A player hovers an item their characters hold in bags, bank, mail and on the AH and reads who has how many where",
  covers = { "agb-583-owned-tooltip" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local me = A.Util.Char()
    local realm = me:match("^.-%-(.+)$")
    local alt1, alt2, alt3 = "Goldbank-" .. realm, "Dustmancer-" .. realm, "Faraway-" .. realm
    local function short(c) return c:match("^(.-)%-") end

    P.step("the player's character holds some linen in bags and bank, an alt has bank and mail units and some on the AH")
    P.game("the holdings, the classes and the line", function()
      local now = time()
      local db = P.db()
      db.inv = {
        [me] = { bags = { [LINEN] = 4 }, bank = { [LINEN] = 2 }, mail = {}, t = { bags = now - 60, bank = now - 90, mail = now - 120 } },
        [alt1] = { bags = {}, bank = { [LINEN] = 11 }, mail = { [LINEN] = 3 }, t = { bank = now - 300, mail = now - 300 } },
        [alt2] = { bags = { [LINEN] = 1 }, bank = {}, mail = {}, t = { bags = now - 300 } },
        [alt3] = { bags = { [2592] = 9 }, bank = {}, mail = {}, t = { bags = now - 300 } }, -- holds other things only
      }
      db.classes = db.classes or {}
      db.classes[me], db.classes[alt1], db.classes[alt2] = "DRUID", "MAGE", "ROGUE"
      db.postings[900583] = { id = 900583, itemID = LINEN, itemName = "Linen Cloth", t = now - 3600, duration = 3, qty = 6, remaining = 6,
        unit = 1000, deposit = 10, state = "open", char = alt1, house = "R-A" }
      A.Inventory.rev = A.Inventory.rev + 1
      A.Data.Changed()
      A.ItemStats.Invalidate()
      A.Tooltip.Config().lines.owned = "always"
    end)

    P.step("hover the linen: the header carries the total, then a row for each holder with its places")
    hoverItem(P, LINEN)
    local rows = ownedRows()
    if not P.expect(#rows == 4, "the block is the header and three rows, one for each holder", table.concat(rows, " // ")) then return end
    P.eq(rows[1], "Owned | 27", "the header's total is on the right: 6 + 14 + 1 + 6 on the AH")
    P.expect(rows[2]:find(short(me), 1, true), "the character you play comes first", rows[2])
    P.expect(rows[2]:find("[bags]4 [bank]2 | 6", 1, true) and not rows[2]:find("[mail]", 1, true) and not rows[2]:find("[ah]", 1, true),
      "its row has its bags and bank and no icon for mail or the AH", rows[2])
    P.expect(rows[3]:find(short(alt1), 1, true) and rows[3]:find("[bank]11 [mail]3 [ah]6 | 20", 1, true),
      "the alt with the most units next: bank, mail and AH in that order, no bags icon", rows[3])
    P.expect(rows[4]:find(short(alt2), 1, true) and rows[4]:find("[bags]1 | 1", 1, true), "an alt with only a bag unit", rows[4])
    P.expect(not P.Ids.plain(P.tooltip()):find(short(alt3), 1, true), "a character that holds other items is not named")

    P.step("every holder's name is in its class colour, after its class icon")
    for _, c in ipairs({ me, alt1, alt2 }) do
      local ln
      for _, l in ipairs(GameTooltip._lines) do if l.text:find("^    ") and l.text:find(short(c), 1, true) then ln = l end end
      P.expect(ln and ln.text:find("UI-CharacterCreate-Classes", 1, true) and ln.text:find("|c%x%x%x%x%x%x%x%x" .. short(c) .. "|r"),
        short(c) .. " has its class icon and a name in colour", ln and ln.text)
    end

    P.step("the line on Alt waits for Alt")
    P.game("the line goes on Alt", function() A.Tooltip.Config().lines.owned = "alt"; A.ItemStats.Invalidate() end)
    hoverItem(P, LINEN)
    P.eq(#ownedRows(), 0, "no Owned rows without Alt")
    hoverItem(P, LINEN, true)
    P.eq(#ownedRows(), 4, "Alt brings the Owned rows")

    P.step("Off drops it")
    P.game("the line goes Off", function() A.Tooltip.Config().lines.owned = "off"; A.ItemStats.Invalidate() end)
    hoverItem(P, LINEN, true)
    P.eq(#ownedRows(), 0, "no Owned rows with the line Off")

    P.game("the line goes back On to look at it", function() A.Tooltip.Config().lines.owned = "always"; A.ItemStats.Invalidate() end)
    hoverItem(P, LINEN)
    P.look("the Owned block", { GameTooltip })
  end,
}
