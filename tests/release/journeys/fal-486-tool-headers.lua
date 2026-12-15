-- Tool headers (FAL-486): Plan, Sniper, Crafts, Disenchant, Vendor and Crates show only controls, in at most two rows, with
-- the (?) and the main action at the right end of the first row. What the info line said sits in the (?) tooltip. On Plan
-- the (?) sits with the gold on hand on the Invest row.

local function sniperPage(P) return P.view().pages.goldmaking end

return {
  name = "fal-486-tool-headers",
  title = "Each Goblinomics tool's header is controls only, in at most two rows, with the (?) and the main action at the right end of the first; the status moved into the (?)",
  covers = { "fal-486-tool-headers", "fal-554-crates-button-wording" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local function plain(s) return P.Ids.plain(s or "") end
    local dp = sniperPage(P)

    -- The header of the open tool: controls only, at most two rows, the (?) and the main action ending the first row.
    local function checkBar(label, o)
      o = o or {}
      local bar, help, create = dp.bar, dp.helpButton, dp.createButton
      P.expect(dp.info == nil, label .. ": the header has no info line")
      if not P.expect(bar:IsVisible() and help:IsVisible(), label .. ": the header shows the (?)") then return end
      local items = {}
      for _, c in ipairs({ bar:GetChildren() }) do
        if c:IsShown() then items[#items + 1] = { name = plain(c.GetText and c:GetText() or c._cname or "?"), top = c:GetTop(), l = c:GetLeft(), r = c:GetRight(), h = c:GetHeight() } end
      end
      for _, m in pairs(dp.chipModules or {}) do
        if m.frame:IsShown() then
          local l, r, top = math.huge, 0, m.frame:GetTop()
          for _, c in pairs(m.chips) do
            if c:IsShown() then l, r = math.min(l, c:GetLeft()), math.max(r, c:GetRight()) end
          end
          items[#items + 1] = { name = "chips", top = top, l = l, r = r, h = m.frame:GetHeight(), chips = true }
        end
      end
      -- the rows: tops that differ by more than half a button are different rows
      local tops, rowH = {}, 0
      for _, it in ipairs(items) do
        if not it.chips then rowH = math.max(rowH, it.h) end
        local found
        for _, t in ipairs(tops) do if math.abs(t - it.top) < 10 then found = true end end
        if not found and not it.chips then tops[#tops + 1] = it.top end
      end
      table.sort(tops, function(a, b) return a > b end)
      P.expect(#tops >= 1 and #tops <= 2, label .. ": the controls take at most two rows (" .. #tops .. ")")
      P.expect(bar:GetHeight() <= 2 * rowH + 8, string.format("%s: the header is %.0f px tall, two rows of %.0f", label, bar:GetHeight(), rowH))
      P.expect(math.abs(help:GetTop() - tops[1]) < 10, label .. ": the (?) is on the first row")
      if create:IsShown() then
        P.expect(math.abs(create:GetTop() - tops[1]) < 10, label .. ": the main action is on the first row")
        P.expect(math.abs(create:GetRight() - bar:GetRight()) <= 3, label .. ": the main action ends the row at the right")
        P.expect(math.abs(create:GetLeft() - 6 - help:GetRight()) <= 3, label .. ": the (?) sits right beside it")
      else
        P.expect(math.abs(help:GetRight() - bar:GetRight()) <= 3, label .. ": the (?) ends the row at the right")
      end
      for _, it in ipairs(items) do
        if it.top > tops[1] - 10 and not it.chips and it.name ~= "(?)" and it.name ~= plain(create:GetText()) then
          P.expect(it.r <= help:GetLeft() + 0.5 or it.l >= help:GetRight() - 0.5, label .. ": '" .. it.name .. "' does not sit under the (?)")
        end
        if it.chips and math.abs(it.top - tops[1]) < 10 then
          P.expect(it.r <= help:GetLeft() + 0.5, label .. ": the section chips on the first row stay left of the (?)")
        end
      end
      -- the only texts in the header are control labels
      for _, r in ipairs({ bar:GetRegions() }) do
        if r.GetText and r:IsShown() then P.expect(#plain(r:GetText() or "") <= 16, label .. ": the header holds no sentence: '" .. plain(r:GetText() or "") .. "'") end
      end
      for _, it in ipairs(items) do P.expect(it.r <= bar:GetRight() + 1 and it.l >= bar:GetLeft() - 1, label .. ": '" .. it.name .. "' is inside the header") end
    end

    local function allTools(size)
      P.open("snipe")
      checkBar("Sniper My list (" .. size .. ")")
      P.click({ pattern = "^Deals %(" })
      P.settle()
      P.expect(dp.minProfitBox:IsVisible() and dp.maxPriceBox:IsVisible(), "Sniper Deals shows the Min profit and Max price boxes in the header")
      P.expect(math.abs(dp.minProfitBox:GetTop() - dp.helpButton:GetTop()) < 10, "the boxes are on the (?)'s row")
      P.expect(dp.minProfitBox.edit.placeholder and plain(dp.minProfitBox.edit.placeholder:GetText()):find("^empty = "), "an empty box shows its default as a placeholder", dp.minProfitBox.edit.placeholder and dp.minProfitBox.edit.placeholder:GetText())
      P.expect(dp.maxPriceBox.edit.placeholder and plain(dp.maxPriceBox.edit.placeholder:GetText()) == "empty = no limit", "Max price: empty = no limit")
      checkBar("Sniper Deals (" .. size .. ")")
      P.open("crafts")
      P.expect(dp.createButton:IsVisible() and plain(dp.createButton:GetText()) == "To Auctionator List", "Crafts has its main action")
      checkBar("Crafts (" .. size .. ")")
      P.open("de")
      checkBar("Disenchant (" .. size .. ")")
      P.open("vendor")
      P.expect(dp.createButton:IsVisible(), "Vendor has its main action")
      checkBar("Vendor (" .. size .. ")")
      P.open("crates")
      P.expect(dp.createButton:IsVisible(), "Crates has its main action")
      checkBar("Crates (" .. size .. ")")
      P.look("crates header " .. size)
    end

    P.step("the first open of Disenchant: the header holds controls only, the (?) says the prices are loading")
    P.size(840, 498)
    P.textSize("largest")
    P.open("de")
    P.expect(dp.info == nil, "the header has no info line while the deals load")
    local tip = P.hover("(?)")
    P.expect(tip and tip:find("Looking through Auctionator's prices for deals...", 1, true), "the (?) says the deals are loading", tip)
    P.unhover()
    P.look("Disenchant header while it loads")
    P.wait(3)

    P.step("a listing Auctionator saw two days ago: the count is in the (?), not on the page")
    local SWORD = 15210
    P.game("Auctionator last saw the Raider Shortsword two days ago", function()
      local api = Auctionator.API.v1
      local real = api.GetAuctionAgeByItemID
      api.GetAuctionAgeByItemID = function(caller, item)
        if item == SWORD then return 2 end
        return real(caller, item)
      end
      for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end
    end)
    P.wait(65)
    P.open("crafts")
    P.open("de")
    P.wait(3)
    P.notSee("no data", "Disenchant's page does not say it")
    P.notSee("Not enough data", "nor the old sentence")
    tip = P.hover("(?)")
    P.expect(tip and tip:find("1 no data: 1 old", 1, true), "the (?) counts the old listing", tip)
    P.unhover()
    P.open("vendor")
    P.wait(1)
    P.notSee("need a scan", "Vendor's page does not say it")
    tip = P.hover("(?)")
    P.expect(tip and tip:find("1 need a scan", 1, true), "Vendor's (?) counts it", tip)
    P.unhover()

    P.step("every tool's header at the smallest window and the largest text")
    allTools("smallest window, largest text")

    P.step("and at the normal window and text size")
    P.textSize("normal")
    P.size(1240, 760)
    P.settle()
    allTools("large window")
    P.size(960, 588)
    P.settle()

    P.step("the Plan: Invest, Min profit, the gold on hand and the (?) share the first row, the filters the second")
    P.open("plan")
    P.wait(2)
    local pv = dp.planView
    P.expect(not dp.bar:IsVisible() or dp.bar:GetHeight() < 1 or not dp.helpButton:IsVisible(), "the Sniper header is hidden on the Plan: the two rows are the header")
    local function right(f) return f:GetRight() end
    P.expect(pv.help:IsVisible(), "the Plan has its (?)")
    P.expect(math.abs(pv.help:GetTop() - pv.box:GetTop()) < 8, "the (?) is on the Invest row")
    P.expect(math.abs(pv.hint:GetTop() - pv.box:GetTop()) < 12, "so is the gold on hand")
    P.expect(pv.hint:GetRight() <= pv.help:GetLeft() + 0.5, "the gold on hand is left of the (?)")
    P.expect(pv.minBox:GetRight() <= pv.hint:GetLeft() + 0.5, "after the Min profit box")
    P.expect(math.abs(right(pv.help) - right(pv.frame)) <= 3, "the (?) ends the row at the right")
    P.expect(pv.quick:GetTop() < pv.box:GetBottom() + 0.5, "the filters are on the second row")
    P.expect(pv.chips.de:GetTop() < pv.box:GetBottom() + 0.5, "with the chips")
    P.notSee("Buys, crafts, cooldowns", "the Plan has no info line: its explanation is in the (?)")
    tip = P.hover(pv.help)
    P.expect(tip and tip:gsub("%s+", " "):find("Buys, crafts, cooldowns, crates, disenchants and vendor deals.", 1, true), "the Plan's (?) holds the explanation", tip)
    P.unhover()
    P.look("plan header")
    P.size(840, 498)
    P.textSize("largest")
    P.settle()
    P.expect(math.abs(pv.help:GetTop() - pv.box:GetTop()) < 8 or math.abs(pv.help:GetTop() - pv.minBox:GetTop()) < 8, "smallest window: the (?) stays on the Invest row")
    P.expect(pv.quick:GetTop() < pv.minBox:GetBottom() + 0.5, "smallest window: the filters stay under it")
    P.look("plan header smallest window")
    P.textSize("normal")
    P.size(960, 588)
  end,
}
