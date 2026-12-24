-- The Flips list ends in a footer (AGB-452): how many flips are shown, how many low-trust ones Show low-trust would add, and
-- how old the player's last scan is. The line above the list (the (?) help) keeps how many items were compared.
local LINEN, RUNECLOTH, MITHRIL = 2589, 14047, 3858

local function plain(P, s) return P.Ids.plain(s or "") end

local SCAN_KEYS = { "TimeOfLastReplicateScan", "TimeOfLastGetAllScan", "TimeOfLastBrowseScan" }

return {
  name = "agb-452-flips-footer",
  title = "A Sniper player reads the Flips footer: flips shown, low-trust hidden and the age of their last scan",
  covers = { "agb-452-flips-footer" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local db = P.db()
    local day = A.Market.DayOf(time())

    -- Auctionator's last scan: `ago` seconds before now, or none.
    local function scanned(ago)
      P.game(ago and ("Auctionator's last scan was " .. ago .. "s ago") or "Auctionator has never scanned", function()
        local st = Auctionator.SavedState
        for _, k in ipairs(SCAN_KEYS) do st[k] = nil end
        if ago then st.TimeOfLastReplicateScan = time() - ago end
      end)
    end

    P.game("three items are cheaper on one auction house than they resell for on the other; one is a bait", function()
      local function both(id, home, bw)
        local k = tostring(id)
        db.candles[k], db.candlesBW[k] = {}, {}
        for d = 0, 3 do
          db.candles[k][day - d] = { o = home, h = home, l = home, c = home, n = 3, a = 40 }
          db.candlesBW[k][day - d] = { o = bw, h = bw, l = bw, c = bw, n = 3, a = 12 }
        end
      end
      db.candles, db.candlesBW, db.settings.sniperShowRisky = {}, {}, nil
      both(LINEN, 10000, 6000)
      both(RUNECLOTH, 10000, 15000)
      both(MITHRIL, 100000, 30000)
      A.Data.Changed()
    end)
    scanned(7200)

    P.step("Flips ends in a footer with the flips shown and the low-trust ones left out")
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    P.click(dp.flipsChip)
    local ft = dp.flipFooter
    P.expect(ft.frame:IsVisible(), "the Flips list has a footer")
    local low = dp.flipsHidden
    if not P.expect(low and low >= 1 and #dp.flips == 3 - low, "a low-trust flip is left out of the list") then return end
    local left, right = plain(P, ft.left:GetText()), plain(P, ft.right:GetText())
    P.eq(left, (A.L["%d shown"]:format(3 - low)) .. ", " .. A.L["%d low-trust hidden"]:format(low), "the footer counts the flips shown and the low-trust ones hidden")
    P.eq(right, A.L["Your scan %s"]:format(A.Util.Ago(7200)), "the footer's right side says how old the last scan is")
    P.notSee("total profit", "a flip's profit is per unit: the footer has no total")
    P.expect(dp.flist.frame:GetBottom() >= ft.frame:GetTop() - 0.5, "the list ends above the footer")
    P.expect(ft.left:GetUnboundedStringWidth() + ft.right:GetUnboundedStringWidth() <= ft.frame:GetWidth(), "the footer text fits its line")
    P.look("Flips footer, low-trust hidden")

    P.step("the line above the list keeps how many items were compared")
    local help = P.hover("(?)")
    P.expect(help and help:find(A.L["%d items compared"]:format(3), 1, true), "the (?) says 3 items were compared", help)
    P.unhover()

    P.step("Show low-trust adds them and the footer stops counting them as hidden")
    P.click(dp.riskyButton)
    left = plain(P, ft.left:GetText())
    P.eq(left, A.L["%d shown"]:format(3), "the footer counts all three flips and no hidden ones")

    P.step("the scan age follows Auctionator: minutes later, and with no scan at all")
    scanned(45 * 60)
    P.wait(20) -- the footer reads the age again every 15 seconds
    P.eq(plain(P, ft.right:GetText()), A.L["Your scan %s"]:format(A.Util.Ago(45 * 60 + 20)), "the footer shows the newer scan")
    scanned(nil)
    P.wait(20)
    P.eq(plain(P, ft.right:GetText()), A.L["No scan yet"], "with no scan the footer says so")
    P.look("Flips footer, no scan yet")

    P.step("leaving Flips takes its footer away")
    P.click(dp.picksChip)
    P.expect(not ft.frame:IsVisible(), "the Flips footer is gone with the view")
  end,
}
