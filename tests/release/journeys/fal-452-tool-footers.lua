-- The footer under the Goldmaking lists (FAL-452): Sniper results, Crafts, Disenchant and Vendor end in one line with
-- how many rows are shown, how many are profitable, their total profit and, on the Sniper, how many low-trust listings
-- are hidden; on the right the age of the last scan ("Your scan 1h ago") or "No scan yet". A narrow window drops parts
-- it cannot fit instead of cutting the text.

local function plain(P, s) return P.Ids.plain(s or "") end

local SCAN_KEYS = { "TimeOfLastReplicateScan", "TimeOfLastGetAllScan", "TimeOfLastBrowseScan" }

return {
  name = "fal-452-tool-footers",
  title = "A Goblinomics player reads the footer under Sniper, Crafts, Disenchant and Vendor: counts, profit and scan age",
  covers = { "fal-452-tool-footers" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local U = A.Util
    local function page() return P.view().pages.goldmaking end

    -- Auctionator's last scan: `ago` seconds before now, or none.
    local function scanned(ago)
      P.game(ago and ("Auctionator's last scan was " .. ago .. "s ago") or "Auctionator has never scanned", function()
        local st = Auctionator.SavedState
        for _, k in ipairs(SCAN_KEYS) do st[k] = nil end
        if ago then st.TimeOfLastReplicateScan = time() - ago end
      end)
    end

    -- The footer counts the rows its list holds: shown, profitable (only when some rows are not), total profit, and
    -- the hidden low-trust ones (only when there are some); the list ends above it.
    local function expectFooter(label, rows, field, hidden, list, scanAge)
      local ft = page().footer
      if not P.expect(ft.frame:IsVisible(), label .. ": the footer shows") then return end
      local left, right = plain(P, ft.left:GetText()), plain(P, ft.right:GetText())
      local n, total = 0, 0
      for _, r in ipairs(rows) do if (r[field] or 0) > 0 then n = n + 1; total = total + r[field] end end
      local want = { A.L["%d shown"]:format(#rows) }
      if n > 0 and n < #rows then want[#want + 1] = A.L["%d profitable"]:format(n) end
      if total > 0 then want[#want + 1] = A.L["total profit %s"]:format(plain(P, U.CoinsShort(total))) end
      if hidden and hidden > 0 then want[#want + 1] = A.L["%d low-trust hidden"]:format(hidden) end
      P.eq(left, table.concat(want, ", "), label .. ": the footer's counts")
      P.eq(right, scanAge, label .. ": the footer's scan age")
      P.expect(ft.left:GetUnboundedStringWidth() + ft.right:GetUnboundedStringWidth() <= ft.frame:GetWidth(), label .. ": the footer text fits its line")
      if list then P.expect(list.frame:GetBottom() >= ft.frame:GetTop() - 0.5, label .. ": the list ends above the footer") end
      return left
    end

    scanned(3600)
    local age = A.L["Your scan %s"]:format(U.Ago(3600))

    P.step("scan the Deals at the AH, then read the Sniper footer")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
    local presses = 0
    while not A.Sniper.Status().done and presses < 40 do
      presses = presses + 1
      P.click(panel.scanBtn)
      P.wait(1)
    end
    P.click(panel.open)
    P.open("snipe")
    scanned(3600)
    P.wait(20) -- the footer reads the age again every 15 seconds
    local dp = page()
    local hidden = dp.hiddenRisky
    if not P.expect(#dp.hits > 0 and hidden > 0, "the scan lists hits and holds back some low-trust ones") then return end
    expectFooter("Sniper", dp.hits, "estProfit", hidden, nil, age)
    P.look("Sniper footer", { P.window() })

    P.step("Show low-trust lists the rest and the hidden part goes")
    local before = #dp.hits
    P.click(dp.riskyButton)
    P.expect(#dp.hits == before + hidden and dp.hiddenRisky == 0, "Show low-trust adds the hidden listings")
    expectFooter("Sniper, low-trust shown", dp.hits, "estProfit", 0, nil, age)
    P.click(dp.riskyButton)
    P.eq(#dp.hits, before, "Hide low-trust takes them away again")
    expectFooter("Sniper, low-trust hidden again", dp.hits, "estProfit", dp.hiddenRisky, nil, age)
    P.step("on a narrow line the footer drops parts, lowest priority first, instead of cutting the text")
    local ft = dp.footer
    local full = plain(P, ft.left:GetText())
    P.expect(full:find("total profit", 1, true) and full:find("low-trust hidden", 1, true), "the Sniper footer has every part to drop", full)
    local stats = ft.stats
    -- The window never gets narrower than 840 px, where every part fits; the same footer on a narrow line is how the
    -- drop shows: the page's own counts on a host frame of each width.
    local host, narrowFt
    P.game("the page's footer counts on a line of each width", function()
      host = CreateFrame("Frame", nil, UIParent)
      host:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
      host:SetSize(600, 60)
      narrowFt = A.UI.CreateToolFooter(host)
      narrowFt:Set(stats)
    end)
    local order = { "shown", "total profit", "low-trust hidden" }
    local lastN = 100
    local dropped = {}
    for _, width in ipairs({ 600, 420, 330, 260, 200, 150, 100, 60 }) do
      P.game("the line is " .. width .. " px wide", function() host:SetWidth(width); narrowFt:Fit() end)
      local l, r = plain(P, narrowFt.left:GetText()), plain(P, narrowFt.right:GetText())
      local n = 0
      for _, key in ipairs(order) do if l:find(key, 1, true) then n = n + 1 else dropped[key] = dropped[key] or width end end
      P.expect(l:find("^%d+ shown"), width .. " px: the shown count always stays", l)
      P.expect(n <= lastN, width .. " px: a part never comes back on a narrower line", l)
      lastN = n
      local need = narrowFt.left:GetUnboundedStringWidth() + ((r ~= "") and 16 + narrowFt.right:GetUnboundedStringWidth() or 0)
      P.expect(need <= width - 16 + 0.5 or l:find("^%d+ shown$"), width .. " px: what remains fits the line", l .. " | " .. r)
      P.expect(narrowFt.left:GetStringWidth() >= narrowFt.left:GetUnboundedStringWidth() - 0.5, width .. " px: the text is not cut", l)
    end
    P.expect(dropped["low-trust hidden"] and (not dropped["total profit"] or dropped["low-trust hidden"] >= dropped["total profit"]),
      "the low-trust count goes before the total profit")
    P.expect(dropped["total profit"], "a narrow enough line drops the total profit too")
    P.game("the narrow test footer is put away", function() narrowFt:Hide(); host:Hide() end)
    ft = dp.footer
    P.eq(plain(P, ft.left:GetText()), full, "the page's own footer still has every part")
    P.ah(false)

    P.step("Crafts, Disenchant and Vendor each end in the same footer")
    P.open("crafts")
    P.wait(3)
    P.expect(#dp.rows > 0, "Crafts lists recipes")
    expectFooter("Crafts", dp.rows, "profit", nil, dp.clist, age)
    P.look("Crafts footer", { P.window() })
    P.open("de")
    P.wait(3)
    P.expect(#dp.de.rows > 0, "Disenchant lists deals")
    expectFooter("Disenchant", dp.de.rows, "profit", nil, dp.de.list, age)
    P.look("Disenchant footer", { P.window() })
    P.open("vendor")
    P.wait(3)
    P.expect(#dp.vd.rows > 0, "Vendor lists deals")
    expectFooter("Vendor", dp.vd.rows, "profit", nil, dp.vd.list, age)

    P.step("Vendor with gear to use then vendor: the footer counts the profitable ones apart")
    P.open("settings")
    local sp = P.view().pages.settings
    P.type(sp.search.edit, "List gear to use then vendor")
    P.click({ pattern = "List gear to use then vendor", within = sp.hits })
    P.click("List gear to use then vendor")
    P.open("vendor")
    P.wait(3)
    local losing = 0
    for _, r in ipairs(dp.vd.rows) do if (r.profit or 0) <= 0 then losing = losing + 1 end end
    P.expect(losing > 0, "gear that loses money is listed with the setting on")
    local left = expectFooter("Vendor with gear to use", dp.vd.rows, "profit", nil, dp.vd.list, age)
    P.expect(left and left:find("profitable", 1, true), "the footer says how many of them are profitable", left)
    P.look("Vendor footer with gear to use", { P.window() })

    P.step("the scan age moves on, turns orange once it is over a day old, and says No scan yet with no scan")
    scanned(2 * 86400)
    P.wait(20)
    ft = dp.footer
    P.eq(plain(P, ft.right:GetText()), A.L["Your scan %s"]:format(U.Ago(2 * 86400 + 20)), "the footer shows the old scan")
    P.expect((ft.right:GetText() or ""):find("|c", 1, true), "an old scan is coloured", ft.right:GetText())
    scanned(nil)
    P.wait(20)
    P.eq(plain(P, ft.right:GetText()), A.L["No scan yet"], "with no scan the footer says so")
    P.expect(ft.frame:IsVisible(), "the footer stays under the list")
    P.look("Vendor footer, no scan yet", { P.window() })

  end,
}
