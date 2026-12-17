-- Where gold came from (Detailed Ledger page): an open Other row, or an open fold of small sources, draws its own Net at
-- a quarter opacity so the rows under it do not read as a second copy of the same gold; closing it restores the amount.
local FADED = 0.25

-- The visible Where gold came from row for which `want(d)` holds (a fold row's data is rebuilt on every fill, so the
-- row is found again after each click).
local function sourceRow(P, want)
  for _, r in ipairs(P.view().pages.ledger.flow.rows) do
    if r:IsVisible() and r.d and want(r.d) then return r end
  end
end
-- Whether a Where gold came from row shows `name` (the chart legend and tooltips name the same sources elsewhere).
local function listed(P, name)
  for _, r in ipairs(P.view().pages.ledger.flow.rows) do
    if r:IsVisible() and r.d and P.Ids.plain(r.label:GetText() or "") == name then return true end
  end
  return false
end
local function isOther(d) return d.key == "other" end
local function isFold(d) return d.fold == true end

local function near(a, b) return a and math.abs(a - b) < 0.01 end

return {
  name = "fal-420-source-parent-fade",
  title = "A player opens and closes Other and a fold of small sources in Where gold came from and its own amount fades and returns",
  covers = { "fal-420-source-parent-fade" },
  features = { "How it works" },
  boot = { pro = false, size = "840x498", text = "largest" },
  run = function(P)
    local A = P.A
    local view = P.view()
    local page = view.pages.ledger
    local char, house = "Fadetester-Normal", "Normal-Alliance"
    local function add(kind, source, amount)
      P.game("record " .. source, function()
        A.OtherGold.Add({ kind = kind, source = source, amount = amount, t = time() - 60, char = char, house = house })
      end)
    end

    P.step("gold from several sources, two of them under 1g, and a few that only show as Other")
    add("other", "Fade test alpha", 30000)
    add("other", "Fade test beta", 20000)
    add("other", "Fade test gamma", 500)
    add("loot", "Loot", 40000)
    add("quest", "Quest", 50000)
    add("vendor", "Vendor", 800)
    add("respec", "Talent respec", -900)
    add("repair", "Repair", -300)
    add("taxi", "Taxi", -400)
    add("trainer", "Trainer", -700)
    add("mail", "Mailer", 300)
    add("trade", "Fade trader", 200)
    P.wait(1)

    P.step("choose the Detailed layout")
    P.open("settings")
    local settings = view.pages.settings
    P.settingsCard("everyday", "window")
    P.click(settings.homePicks.homeLedger.detailed)
    P.open("ledger")
    P.choose(view.filters, char)
    P.see("Where gold came from")

    P.step("Other is closed: its amount is at full opacity and its sources are hidden")
    local other = sourceRow(P, isOther)
    if not P.expect(other, "Where gold came from lists an Other row") then return end
    P.expect(near(other.net:GetAlpha(), 1), "a closed Other draws its Net at full opacity", other.net:GetAlpha())
    P.expect(other.label:GetText():find(" +", 1, true), "a closed Other is marked +", other.label:GetText())
    P.notSee("Fade test alpha")

    P.step("open Other: its Net fades and its sources show under it")
    P.click(other)
    other = sourceRow(P, isOther)
    P.expect(near(other.net:GetAlpha(), FADED), "an open Other draws its Net at a quarter opacity", other.net:GetAlpha())
    P.expect(other.label:GetText():find(" -", 1, true), "an open Other is marked -", other.label:GetText())
    P.see("Fade test alpha")
    P.see("Fade test beta")
    P.see("Fade test gamma")
    for _, r in ipairs(page.flow.rows) do
      if r:IsVisible() and r.d and r.d.kind == "other" then
        P.expect(near(r.net:GetAlpha(), 1), "a source under Other keeps its Net at full opacity: " .. tostring(r.d.label), r.net:GetAlpha())
      end
    end
    P.look("Other open, its own Net faded")

    P.step("close Other: its Net is back to full and its sources are gone")
    P.click(other)
    other = sourceRow(P, isOther)
    P.expect(near(other.net:GetAlpha(), 1), "a closed Other draws its Net at full opacity again", other.net:GetAlpha())
    P.expect(other.label:GetText():find(" +", 1, true), "Other is marked + again", other.label:GetText())
    P.notSee("Fade test alpha")

    P.step("the small sources are folded into one row at full opacity")
    local fold = sourceRow(P, isFold)
    if not P.expect(fold, "the window fits too few rows, so the sources under 1g fold into one row") then return end
    local names = {}
    for _, r in ipairs(fold.d.rows) do names[#names + 1] = r.label end
    P.expect(#names >= 2, "the fold holds several sources", #names)
    P.expect(near(fold.net:GetAlpha(), 1), "a closed fold draws its Net at full opacity", fold.net:GetAlpha())
    P.expect(fold.label:GetText():find(" +", 1, true), "a closed fold is marked +", fold.label:GetText())
    for _, name in ipairs(names) do P.expect(not listed(P, name), name .. " waits inside the closed fold") end

    P.step("open the fold: its Net fades and the folded sources show under it")
    P.click(fold)
    fold = sourceRow(P, isFold)
    P.expect(near(fold.net:GetAlpha(), FADED), "an open fold draws its Net at a quarter opacity", fold.net:GetAlpha())
    P.expect(fold.label:GetText():find(" -", 1, true), "an open fold is marked -", fold.label:GetText())
    -- the sources are the list's last lines: scroll down as a player does
    P.wheel(page.flow.panel, -10)
    fold = sourceRow(P, isFold)
    P.expect(fold and near(fold.net:GetAlpha(), FADED), "the fold stays faded while its sources scroll into view", fold and fold.net:GetAlpha())
    for _, name in ipairs(names) do P.expect(listed(P, name), name .. " shows under the open fold") end
    P.look("fold open, its own Net faded")

    P.step("close the fold: its Net is back to full and its sources are gone")
    P.click(fold)
    fold = sourceRow(P, isFold)
    if P.expect(fold, "the fold row is on screen after closing it") then
      P.expect(near(fold.net:GetAlpha(), 1), "a closed fold draws its Net at full opacity again", fold.net:GetAlpha())
      P.expect(fold.label:GetText():find(" +", 1, true), "the fold is marked + again", fold.label:GetText())
    end
    for _, name in ipairs(names) do P.expect(not listed(P, name), name .. " is back inside the closed fold") end
  end,
}
