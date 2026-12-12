-- Bags > Stash: a player switches to Stash, filters by the character holding the items and changes the held-stock
-- window. The holdings and Auctionator prices are fixed, including an item with no 7-day-old price.
local LINEN, WOOL, SILK = 2589, 2592, 4306

local function plain(s)
  return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function rowOf(col, id)
  for _, r in ipairs(col.rows) do
    if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
  end
end

local function rowText(P, col, id, field, want, why)
  local r = rowOf(col, id)
  if P.expect(r ~= nil, why .. ": row is visible") then P.eq(plain(r[field]:GetText()), want, why) end
end

return {
  name = "fal-385-bags-stash",
  title = "A player filters Bags > Stash by holder and compares held stock over 24 hours and 7 days",
  covers = { "fal-385-bags-stash" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local me = A.Util.Char()
    local myName, realm = me:match("^(.-)%-(.+)$")
    local alt = "Goldbank-" .. realm

    P.step("open Bags and let the login bag scan finish")
    P.open("bags")
    P.wait(4)
    local bc = P.view().pages.bags.columns

    P.step("the saved holdings and Auctionator prices are known")
    P.game("seed two holders and fixed Stash prices", function()
      local now = time()
      local db, adb, api = P.db(), Auctionator.Database, Auctionator.API.v1
      db.inv = {
        [me] = { bags = { [LINEN] = 10, [WOOL] = 5 }, bank = { [SILK] = 4 }, mail = {},
          t = { bags = now - 60, bank = now - 120, mail = now - 180 } },
        [alt] = { bags = { [LINEN] = 30 }, t = { bags = now - 300 } },
      }
      local current = { [LINEN] = 10000, [WOOL] = 20000, [SILK] = 5000 }
      local today = math.floor((now - Auctionator.Constants.SCAN_DAY_0) / 86400)
      local history = {
        [tostring(LINEN)] = { { 1, 8000 }, { 7, 12500 } },
        [tostring(WOOL)] = { { 1, 19000 }, { 7, 16000 } },
        [tostring(SILK)] = { { 1, 4000 } },
      }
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
      A.Data.Changed()
    end)

    P.step("switch to Stash for every holder")
    P.click(bc.viewButtons.stash)
    P.eq(A.UI.Settings().bagsView, "stash", "the Stash switch is saved")
    P.eq(bc:Char(), me, "Stash opens on the character you play")
    P.choose(bc.dropdown.frame, "All characters")
    P.see("Bank")
    P.see("Mail")
    local bags, bank = bc.cols[1], bc.cols[2]
    rowText(P, bags, LINEN, "tag", "x40 · 2 characters", "Linen names both holders")
    rowText(P, bags, LINEN, "pct", "-20.0%", "Linen 7d change")
    rowText(P, bags, WOOL, "tag", "x5 · " .. myName, "Wool names its holder")
    rowText(P, bags, WOOL, "pct", "+25.0%", "Wool 7d change")
    rowText(P, bank, SILK, "pct", "-", "Silk has no 7d-old price")
    P.expect(plain(bc.total:GetText()):find("-13.8% 7d", 1, true), "the headline compares priced units over 7d", plain(bc.total:GetText()))
    P.expect(plain(bc.note:GetText()):find("1 without a price 7d ago", 1, true), "the footer counts the item without an old price", plain(bc.note:GetText()))

    P.step("filter to the alt that holds Linen only")
    P.choose(bc.dropdown.frame, "Goldbank")
    P.eq(bc:Char(), alt, "the holder filter shows")
    rowText(P, bags, LINEN, "tag", "x30", "Linen counts only the alt's units")
    P.eq(rowOf(bags, WOOL), nil, "Wool is hidden for the alt")
    P.see("Goldbank's bank has not been read yet. Open the bank once on Goldbank.")

    P.step("compare the alt's held stock with 24 hours ago")
    P.click(bc.windowButtons[1])
    P.eq(A.UI.Settings().bagsWindow, 1, "the 24h window is saved")
    rowText(P, bags, LINEN, "pct", "+25.0%", "Linen 24h change for the alt")
    P.expect(plain(bc.total:GetText()):find("+25.0% 24h", 1, true), "the alt headline compares 24h", plain(bc.total:GetText()))

    P.step("filter to the main character and return to 7 days")
    P.choose(bc.dropdown.frame, myName)
    P.eq(bc:Char(), me, "the main character filter shows")
    rowText(P, bags, LINEN, "tag", "x10", "Linen counts only the main character's units")
    rowText(P, bags, WOOL, "pct", "+5.3%", "Wool 24h change")
    rowText(P, bank, SILK, "pct", "+25.0%", "Silk has a 24h-old price")
    P.notSee("without a price 24h ago", "every 24h item has an old price")
    P.click(bc.windowButtons[7])
    P.eq(A.UI.Settings().bagsWindow, nil, "7d is the default window")
    rowText(P, bank, SILK, "pct", "-", "Silk still has no 7d-old price")
    P.see("1 without a price 7d ago")
    P.look("bags stash with a missing old price")
  end,
}
