-- Bags > Stash: the person chip hides the holder part of each row's "x40 · 2 characters" tag, keeps the count, gives
-- the item names the room, keeps the holders in the hover, is saved across a /reload, and brings the names back. The
-- Not read yet note over the Bank and Mail columns counts the characters while the names are hidden (FAL-532).
local LINEN, WOOL = 2589, 2592

local function plain(s)
  return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function rowOf(col, id)
  for _, r in ipairs(col.rows) do
    if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
  end
end

local function seed(P)
  local A = P.A
  local me = A.Util.Char()
  local realm = me:match("^.-%-(.+)$")
  local alt = "Goldbank-" .. realm
  P.game("seed two holders and fixed prices", function()
    local now = time()
    P.db().inv = {
      [me] = { bags = { [LINEN] = 10, [WOOL] = 5 }, bank = {}, mail = {}, t = { bags = now - 60, bank = now - 120, mail = now - 180 } },
      [alt] = { bags = { [LINEN] = 30 }, t = { bags = now - 300 } },
    }
    local adb, api = Auctionator.Database, Auctionator.API.v1
    local current = { [LINEN] = 10000, [WOOL] = 20000 }
    local today = math.floor((now - Auctionator.Constants.SCAN_DAY_0) / 86400)
    local history = { [tostring(LINEN)] = { { 7, 12500 } }, [tostring(WOOL)] = { { 7, 16000 } } }
    local price, priceHistory = api.GetAuctionPriceByItemID, adb.GetPriceHistory
    api.GetAuctionPriceByItemID = function(caller, id) return current[id] or price(caller, id) end
    function adb:GetPriceHistory(key)
      local days = history[tostring(key)]
      if not days then return priceHistory(self, key) end
      local out = {}
      for _, d in ipairs(days) do
        out[#out + 1] = { rawDay = today - d[1], minSeen = d[2], maxSeen = d[2], available = 1 }
      end
      return out
    end
    A.History.Bump()
    A.Inventory.rev = A.Inventory.rev + 1
    A.Data.Changed()
  end)
  return me, alt
end

return {
  name = "fal-438-bags-names",
  title = "A player hides the holder names on the Bags Stash rows with the person chip and brings them back",
  covers = { "fal-438-bags-names", "fal-532-bags-unread-names" },
  features = { "Selling" },
  boot = { pro = false },
  phases = {
    function(P)
      local A = P.A
      P.step("open Bags and let the login bag scan finish")
      P.open("bags")
      P.wait(4)
      local me, alt = seed(P)
      local bc = P.view().pages.bags.columns
      local myName = me:match("^(.-)%-")

      P.step("the person chip belongs to Stash and starts on")
      P.expect(not bc.namesButton:IsVisible(), "Sell action has no person chip")
      P.click(bc.viewButtons.stash)
      P.choose(bc.dropdown.frame, "All characters")
      P.expect(bc.namesButton:IsVisible() and bc.namesButton.selected, "the person chip is on in Stash")
      P.hover(bc.namesButton)
      P.expect(P.tooltip():find("Character names", 1, true), "the person chip explains itself", P.tooltip())
      P.unhover()
      local bags = bc.cols[1]
      local linen, wool = rowOf(bags, LINEN), rowOf(bags, WOOL)
      P.eq(plain(linen.tag:GetText()), "x40 · 2 characters", "Linen names both holders")
      P.eq(plain(wool.tag:GetText()), "x5 · " .. myName, "Wool names its holder")
      P.see("Not read yet: Goldbank", "the Bank column names the character whose bank was never read")
      local nameW = wool.name:GetWidth()

      P.step("hide the names with the chip")
      P.click(bc.namesButton)
      P.eq(A.UI.Settings().bagsNoNames, true, "the hidden names are saved")
      P.expect(not bc.namesButton.selected, "the chip shows off")
      linen, wool = rowOf(bags, LINEN), rowOf(bags, WOOL)
      P.eq(plain(linen.tag:GetText()), "x40", "Linen keeps its count and loses the holder")
      P.eq(plain(wool.tag:GetText()), "x5", "Wool keeps its count and loses the holder")
      P.expect(wool.name:GetWidth() > nameW, "the item name gets the freed room", nameW .. " -> " .. wool.name:GetWidth())
      P.see("Not read yet: 1 character", "the Bank column counts the unread character instead")
      P.notSee("Goldbank", "no character name is left on the page")
      P.look("bags stash without the holder names")

      P.step("the hover still lists who holds each item")
      P.hover(linen)
      local tip = P.tooltip() or ""
      P.expect(tip:find(myName, 1, true) and tip:find("Goldbank", 1, true), "Linen's hover lists both holders", tip)
      P.hover(wool)
      tip = P.tooltip() or ""
      P.expect(tip:find(myName, 1, true), "Wool's hover names its one holder", tip)
      P.unhover()
    end,
    function(P)
      local A = P.A
      P.step("after a reload the names stay hidden")
      P.open("bags")
      P.wait(4)
      seed(P)
      local bc = P.view().pages.bags.columns
      P.click(bc.viewButtons.stash)
      P.choose(bc.dropdown.frame, "All characters")
      P.expect(not bc.namesButton.selected, "the chip is still off")
      local linen = rowOf(bc.cols[1], LINEN)
      P.eq(plain(linen.tag:GetText()), "x40", "Linen shows only its count")

      P.step("bring the names back")
      P.click(bc.namesButton)
      P.eq(A.UI.Settings().bagsNoNames, nil, "showing the names is the default and is not saved")
      linen = rowOf(bc.cols[1], LINEN)
      P.eq(plain(linen.tag:GetText()), "x40 · 2 characters", "Linen names its holders again")
      P.see("Not read yet: Goldbank", "the Bank column names the unread character again")
    end,
  },
}
