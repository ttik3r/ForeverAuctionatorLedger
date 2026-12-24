-- Item tooltips: with AuctionMaster installed, the Tooltip Editor's AuctionMaster line (off to start) shows its usual
-- price, its lowest listing and how old that is, but only where Auctionator has no price for the item or one over
-- DealMath.MAX_AGE days old (AGB-326). AuctionMaster's public API is mocked; nothing else of it runs here.
local LINEN, WOOL = 2589, 2592

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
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

local function amRow(P)
  for _, ln in ipairs(GameTooltip._lines or {}) do
    local r = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
    if r:sub(1, #"AuctionMaster") == "AuctionMaster" then return r end
  end
end

return {
  name = "agb-326-am-price",
  title = "A player with AuctionMaster turns on its tooltip line, sees AuctionMaster's price on an item Auctionator can't price or priced long ago, and none on a freshly scanned one",
  covers = { "agb-326-am-price" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local asked = {}

    P.step("AuctionMaster is installed: its API prices every item at 1g 20s usual, 1g 10s lowest, seen 3 hours ago")
    P.game("AuctionMaster loads with its public API", function()
      AuctionMaster = { API = {
        GetUsualPrice = function(item) asked[#asked + 1] = item; return 12000 end,
        GetLowestPrice = function() return 11000 end,
        GetDataAge = function() return 3 * 3600 end,
      } }
    end)
    P.game("Auctionator has no price for Wool Cloth and today's price for Linen Cloth", function()
      local api, db = Auctionator.API.v1, Auctionator.Database
      local price, getPrice = api.GetAuctionPriceByItemID, db.GetPrice
      api.GetAuctionPriceByItemID = function(c, id) if id == WOOL then return nil end return price(c, id) end
      db.GetPrice = function(self, key) if tostring(key) == tostring(WOOL) then return nil end return getPrice(self, key) end
      api.GetAuctionAgeByItemID = function() return 0 end
      db.GetPriceAge = function() return 0 end
      A.History.Bump()
    end)
    P.expect(A.History.HomePrice(WOOL) == nil, "Auctionator has no Wool Cloth price")
    P.expect((A.History.HomePrice(LINEN) or 0) > 0, "Auctionator has a Linen Cloth price")

    P.step("the line starts Off: no AuctionMaster row, and AuctionMaster is not asked")
    P.eq(A.Tooltip.Config().lines.auctionMaster, "off", "the AuctionMaster line starts Off")
    hoverItem(P, WOOL, true)
    P.expect(not amRow(P), "no AuctionMaster row while the line is Off", P.tooltip())
    P.eq(#asked, 0, "AuctionMaster is never asked while the line is Off")

    P.step("the Tooltip Editor sets the AuctionMaster line to Shift")
    P.tipLine("auctionMaster", "shift")
    P.press("close the Tooltip Editor", A.UI.TooltipEditor.Close)
    P.eq(A.Tooltip.Config().lines.auctionMaster, "shift", "the line stores Shift")

    P.step("Wool Cloth, no Auctionator price: Shift shows AuctionMaster's usual price, its lowest and its age")
    hoverItem(P, WOOL)
    P.expect(not amRow(P), "no row without Shift", P.tooltip())
    hoverItem(P, WOOL, true)
    local row = amRow(P)
    P.expect(row and row:find("(lowest " .. P.Ids.plain(A.Util.CoinsShort(11000)) .. ", 3h ago)", 1, true)
      and row:find(P.Ids.plain(A.Util.CoinsShort(12000)), 1, true), "the row reads the usual price, then lowest and 3h ago", row or P.tooltip())
    P.expect(type(asked[#asked]) == "string" and asked[#asked]:find("item:" .. WOOL, 1, true), "AuctionMaster is asked by the item link", tostring(asked[#asked]))

    P.step("Linen Cloth, Auctionator priced today: no AuctionMaster row")
    local before = #asked
    hoverItem(P, LINEN, true)
    P.expect(not amRow(P), "no AuctionMaster row on a fresh Auctionator price", P.tooltip())
    P.eq(#asked, before, "AuctionMaster is not asked when Auctionator's price is fresh")

    P.step("Linen Cloth last scanned 10 days ago: the AuctionMaster row comes back")
    P.game("Auctionator's Linen Cloth price is 10 days old", function()
      Auctionator.API.v1.GetAuctionAgeByItemID = function(c, id) return id == LINEN and 10 or 0 end
      Auctionator.Database.GetPriceAge = function(self, key) return tostring(key) == tostring(LINEN) and 10 or 0 end
      A.History.Bump()
    end)
    hoverItem(P, LINEN, true)
    P.expect(amRow(P), "the AuctionMaster row shows on a stale Auctionator price", P.tooltip())

    P.step("AuctionMaster removed: no row and no error")
    P.game("AuctionMaster is disabled", function() AuctionMaster = nil end)
    hoverItem(P, WOOL, true)
    P.expect(not amRow(P), "no AuctionMaster row without AuctionMaster", P.tooltip())
    P.press("release Shift", P.PG.setMods, false, false, false)
    P.unhover()
  end,
}
