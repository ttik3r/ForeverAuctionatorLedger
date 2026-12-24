-- The (?) help tooltips (AGB-487): a gold title, a short intro, headed sections (how it is ranked, filters and settings,
-- clicks), formulas on their own coloured line, a dim last line, every line wrapped narrow; what the tool is doing right
-- now shows in orange under the title and the (?) turns gold while there is something to read.

local function sniperPage(P) return P.view().pages.goldmaking end

return {
  name = "agb-487-help-tooltips",
  title = "The (?) of every Goblinomics tool opens a laid-out tooltip: gold title, intro, headed sections, formulas, narrow lines, its clicks, and an orange status while the tool is busy",
  covers = { "agb-487-help-tooltips" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local S = A.UI.Skin
    local T = S.TIP
    local function plain(s) return P.Ids.plain(s or "") end
    local function near(a, b) return math.abs(a - b) < 0.01 end
    local function colourIs(l, c) return near(l.r, c[1]) and near(l.g, c[2]) and near(l.b, c[3]) end
    -- The tooltip's lines while the mouse is over the (?): { text, colour name } per line, without the blank spacers.
    local function readHelp()
      local tip = P.hover("(?)")
      if not P.expect(tip and #GameTooltip._lines > 0, "hovering the (?) opens a tooltip") then return nil end
      local out = {}
      for _, l in ipairs(GameTooltip._lines) do
        local colour = "?"
        for name, c in pairs(T) do if colourIs(l, c) then colour = name end end
        out[#out + 1] = { raw = l.text, text = plain(l.text), colour = colour, width = S.TipTextWidth(plain(l.text)), r = l.r, g = l.g, b = l.b }
      end
      return out
    end
    local function find(lines, text, from)
      for i = from or 1, #lines do if lines[i].text:find(text, 1, true) then return lines[i], i end end
    end
    local function leave() P.unhover() end
    -- A tool's help: the layout the changelog promises.
    local function checkHelp(label, title, o)
      local lines = readHelp()
      if not lines then return end
      local first = lines[1]
      P.expect(first.text == title and first.colour == "gold", label .. ": the title is '" .. title .. "' in gold", first.text .. " " .. first.colour)
      local at = 2
      while lines[at] and lines[at].colour == "orange" do at = at + 1 end -- a status sits under the title
      local intro = lines[at]
      P.expect(intro and intro.colour == "white" and #intro.text > 10, label .. ": a short intro in white follows", intro and intro.text)
      local how, hi = find(lines, "How it is ranked")
      P.expect(how and how.colour == "blue", label .. ": 'How it is ranked' is a blue heading")
      local formula = false
      for _, l in ipairs(lines) do if l.colour == "calc" then formula = true end end
      P.expect(formula, label .. ": the formula has its own colour")
      local heads, last = 0, nil
      for i, l in ipairs(lines) do
        if l.colour == "blue" then
          heads = heads + 1
          P.expect(lines[i - 1] and lines[i - 1].text == "", label .. ": a blank line sits before the heading '" .. l.text .. "'")
          last = l
        end
      end
      P.expect(heads >= 2, label .. ": the help has headed sections (" .. heads .. ")")
      P.expect(last and last.text == "Clicks", label .. ": the last section is 'Clicks'", last and last.text)
      for _, key in ipairs(o.keys) do
        local k = find(lines, key .. ":")
        P.expect(k and k.raw:find("|cffffd100", 1, true), label .. ": a '" .. key .. "' row has its key in gold")
      end
      for _, l in ipairs(lines) do
        P.expect(l.width <= S.HELP_WIDTH, string.format("%s: '%s' is %d px, no wider than %d", label, l.text, l.width, S.HELP_WIDTH))
      end
      if o.dim then
        local dim = lines[#lines]
        P.expect(dim.colour == "dim" and dim.text:find(o.dim, 1, true), label .. ": the last line is dim: " .. dim.text)
      end
      leave()
      return lines
    end

    P.step("Disenchant, opened first, is still looking through the prices: the (?) is gold and says so in orange under the title")
    P.size(840, 498)
    P.textSize("largest")
    P.open("de")
    local dp = sniperPage(P)
    P.eq(dp.helpButton.tint, "gold", "the (?) is gold while there is a status")
    local busy = { dp.helpButton.fs:GetTextColor() }
    local lines = readHelp()
    if not lines then return end
    P.eq(lines[1].text, "Disenchant", "the title")
    P.expect(lines[1].colour == "gold", "the title is gold")
    P.eq(lines[2].text, "Looking through Auctionator's prices for deals...", "the status sits under the title")
    P.expect(lines[2].colour == "orange", "in orange")
    P.expect(lines[3].colour == "white", "then the intro")
    leave()
    P.look("Disenchant while it looks through the prices")

    P.step("the walk ends: no status, the (?) is not gold, the help starts with the intro")
    P.wait(3)
    P.eq(dp.helpButton.tint, nil, "the (?) is plain with nothing to read")
    local idle = { dp.helpButton.fs:GetTextColor() }
    P.expect(not (near(busy[1], idle[1]) and near(busy[2], idle[2]) and near(busy[3], idle[3])), "its colour changed from the gold")
    lines = readHelp()
    if not lines then return end
    P.expect(lines[2].colour == "white" and lines[2].text ~= "Looking through Auctionator's prices for deals...", "no status line under the title")
    leave()

    P.step("Auctionator last saw the Raider Shortsword two days ago: the status counts it, in orange, and the (?) turns gold")
    local SWORD = 15210
    P.game("Auctionator last saw the Raider Shortsword two days ago", function()
      P.ages = P.ages or {}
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
    lines = readHelp()
    if not lines then return end
    P.expect(lines[2].colour == "orange" and lines[2].text:find("^%d+ no data: %d+ old, %d+ shaky$"), "the status counts the old listing in orange", lines[2].text)
    P.eq(dp.helpButton.tint, "gold", "the (?) is gold again")
    P.expect(lines[3].colour == "white", "the intro follows the status")
    leave()

    P.step("every tool's (?): title, intro, headed sections, formulas, lines of 300 px at most, its clicks")
    P.size(960, 588)
    P.textSize("normal")
    P.settle()
    P.open("plan")
    P.wait(2)
    local pv = dp.planView
    -- the Plan's (?) is the plan view's
    lines = readHelp()
    if lines then
      P.expect(lines[1].text == "Plan" and lines[1].colour == "gold", "Plan: the title is gold")
      P.expect(lines[2].colour == "white", "Plan: an intro follows")
      P.expect(find(lines, "Filters and settings") and find(lines, "Filters and settings").colour == "blue", "Plan: a 'Filters and settings' heading")
      P.expect(find(lines, "Net = ") and find(lines, "Net = ").colour == "calc", "Plan: the net formula has its own colour")
      P.expect(find(lines, "Return = ") and find(lines, "Return = ").colour == "calc", "Plan: the return formula has its own colour")
      local k = find(lines, "Click:")
      P.expect(k and k.raw:find("|cffffd100", 1, true), "Plan: the Click row has its key in gold")
      P.expect(lines[#lines].colour == "dim" and lines[#lines].text:find("Suggestions only", 1, true), "Plan: the last line is dim", lines[#lines].text)
      for _, l in ipairs(lines) do P.expect(l.width <= S.HELP_WIDTH, "Plan: '" .. l.text .. "' is no wider than " .. S.HELP_WIDTH) end
      leave()
    end
    P.eq(pv.help.tint, nil, "Plan: nothing to read, so the (?) is plain")

    P.open("snipe")
    checkHelp("Sniper", "Sniper", { keys = { "Scan", "Wheel up", "Wheel down", "Right-click" } })
    P.open("crafts")
    checkHelp("Crafts", "Crafts", { keys = { "Right-click" } })
    P.open("de")
    local deLines = checkHelp("Disenchant", "Disenchant", { keys = { "Shift-click", "Right-click" } })
    P.open("vendor")
    checkHelp("Vendor", "Vendor", { keys = { "Shift-click", "Right-click" } })
    P.click("Craft for vendor")
    checkHelp("Vendor crafts", "Vendor", { keys = { "Shift-click", "Right-click" } })
    P.click("Under the vendor price")
    P.open("crates")
    checkHelp("Crates", "Crates", { keys = { "Shift-click", "Right-click" } })
    P.click("Writs")
    checkHelp("Writs", "Crates", { keys = { "Shift-click", "Right-click" } })

    P.step("the tooltip stays narrow when the text is largest")
    P.size(840, 498)
    P.textSize("largest")
    P.open("vendor")
    lines = readHelp()
    if lines then
      for _, l in ipairs(lines) do P.expect(l.width <= S.HELP_WIDTH, "largest text: '" .. l.text .. "' is no wider than " .. S.HELP_WIDTH) end
      leave()
    end
    P.textSize("normal")
    P.size(960, 588)
  end,
}
