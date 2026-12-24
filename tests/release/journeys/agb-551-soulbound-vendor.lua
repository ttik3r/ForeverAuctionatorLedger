-- AGB-551: gear once worn is soulbound and can never go on the AH. Bags > Stash gives the bound copies a row of their
-- own at the vendor price, with "vendor" in the % column, and Stats > Capital values them the same way, uncut, next to
-- a free copy of the same item at its AH price.
local SWORD = 15210 -- Raider Shortsword: gear with an Auctionator price and a vendor price in the playground world

local function plain(s)
  return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

-- The sword's free or soulbound row in a Stash column.
local function stashRow(col, bound)
  for _, r in ipairs(col.rows) do
    local it = r:IsVisible() and r.e and r.e.it
    if it and it.itemID == SWORD and (it.bound and true or false) == bound then return r end
  end
end

-- The sword's free or soulbound row in Stats > Capital's item list, after opening the section afresh.
local function capitalRow(P, bound)
  P.open("stats")
  local page = P.view().pages.stats
  P.click(page.rows.capital)
  for _, r in ipairs(page.sections.capital.rows or {}) do
    if r.itemID == SWORD and not r.vk and (r.bound and true or false) == bound then return r end
  end
end

return {
  name = "agb-551-soulbound-vendor",
  title = "A player wears a sword and carries another: the worn one counts at its vendor price in Bags > Stash and Stats > Capital",
  covers = { "agb-551-soulbound-vendor" },
  features = { "Selling", "Stats", "What gets counted" },
  boot = { pro = true },
  run = function(P)
    local A, U = P.A, P.A.Util
    local vendor = A.History.VendorPrice(SWORD)
    local ahNet = A.Market.HeldValue(tostring(SWORD), time())
    if not P.expect(vendor and ahNet and ahNet ~= vendor, "the sword has a vendor price and another AH value in the playground",
      tostring(vendor) .. " " .. tostring(ahNet)) then return end

    P.step("open Bags and let the login bag scan finish")
    P.open("bags")
    P.wait(4)
    local bc = P.view().pages.bags.columns

    P.step("a worn, soulbound sword lands in the bags next to the one the player already carries")
    local me = U.Char()
    local function bagged() return (P.db().inv[me].bags or {})[SWORD] or 0 end
    local before = bagged()
    if not P.expect(before > 0, "the playground bags already hold a sword never worn") then return end
    P.bagAdd(SWORD, 1, nil, true)
    P.wait(1)
    P.eq(bagged(), before + 1, "the bag scan counts the worn sword")

    P.step("Bags > Stash: the worn sword has a row of its own at the vendor price")
    P.click(bc.viewButtons.stash)
    local bags = bc.cols[1]
    local free, bound = stashRow(bags, false), stashRow(bags, true)
    for _ = 1, 30 do -- scroll the Bags column down to the swords, as a player does
      if free and bound then break end
      P.wheel(bags.frame, -1)
      free, bound = stashRow(bags, false), stashRow(bags, true)
    end
    if P.expect(free and bound, "the sword has a free row and a soulbound row") then
      P.eq(bound.e.it.count, 1, "the soulbound row holds the worn sword")
      P.eq(bound.e.it.total, vendor, "and is worth what a vendor pays")
      P.eq(plain(bound.pct:GetText()), "vendor", "its % column says vendor: a vendor price does not move")
      P.eq(free.e.it.count, before, "the free row holds the swords never worn")
      local ahNow = A.Market.HeldPrices()(SWORD)
      P.expect(ahNow and ahNow ~= vendor, "the sword's AH price now is not its vendor price", tostring(ahNow))
      P.eq(free.e.it.total, before * (ahNow or 0), "at their AH price now, after the cut")
      local tip = P.hover(bound)
      P.expect(tip and tip:find("Soulbound", 1, true) and tip:find(plain(U.CoinsShort(vendor)), 1, true),
        "the soulbound row's tooltip says Soulbound and its vendor price", tip)
      P.unhover()
    end
    P.look("bags stash with a soulbound sword")

    P.step("Stats > Capital: the worn sword is a row of its own at the vendor price, uncut")
    local cr = capitalRow(P, true)
    if P.expect(cr, "Stats > Capital lists the soulbound sword") then
      P.eq(cr.held, 1, "the soulbound row holds the worn sword")
      P.eq(cr.value, vendor, "valued at the vendor price, no AH cut")
      P.eq(cr.days, nil, "a soulbound sword never sells on the AH: no days to sell")
    end
    local pr = capitalRow(P, false)
    P.expect(pr and pr.held >= before, "the free swords keep a row of their own", tostring(pr and pr.held))
    P.eq(pr and pr.value, pr and pr.held * ahNet, "at their AH value after the cut")
    P.look("Stats > Capital with a soulbound sword")
  end,
}
