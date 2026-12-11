-- Ledger home: the percent against the previous period only shows against a real base of the same sign, the fifth
-- tile is Next move, and a day or less draws the profit curve per hour (also in both CSV exports).
local function plain(P, text) return (P.Ids.plain(text or "")) end

-- Settings > Data & backups > Export CSV for the page that was open before; returns the CSV rows' dates.
local function exportDates(P, page)
  P.open("settings")
  local settings = P.view().pages.settings
  P.click(settings.rows.data)
  P.settingsTab("export")
  local target = { text = P.A.L["Export CSV..."], within = settings.scroll }
  while not P.has(target) do
    local before = settings.scroll:GetVerticalScroll()
    P.wheel(settings.scroll, -4)
    if settings.scroll:GetVerticalScroll() == before then break end
  end
  P.click(target)
  local d = AHLedgerExportFrame
  P.expect(d and d:IsShown(), "Export CSV opens the copyable window")
  local dates, head = {}, nil
  for line in ((d and d.edit:GetText()) or ""):gmatch("[^\n]+") do
    if not head then head = line else dates[#dates + 1] = line:match("^([^,]*),") end
  end
  P.escape()
  P.open(page)
  return dates, head
end

local function allMatch(P, dates, pattern, message)
  local bad
  for _, d in ipairs(dates) do if not d:find(pattern) then bad = d; break end end
  P.expect(#dates > 0 and not bad, message, bad and ("e.g. " .. bad) or "no rows")
end

local HOUR, DAY = "^%d+%-%d+%-%d+ %d+:00$", "^%d+%-%d+%-%d+$"

return {
  name = "fal-388-ledger-home",
  title = "A player reads the Ledger home tiles, the Next move tile and the hourly 1d profit curve and its exports",
  covers = { "fal-388-ledger-home" },
  features = { "How it works", "Backups, imports and exports" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local page = view.pages.ledger
    local char, house = "Hometester-Normal", "Normal-Alliance"
    local function add(t, amount)
      P.game("record " .. amount .. " copper", function()
        A.OtherGold.Add({ kind = "loot", source = "Home test loot", amount = amount, t = t, char = char, house = house })
      end)
      P.wait(1)
    end
    local yesterday = A.Util.DayStart(time(), -1) + 1

    P.step("a few copper yesterday and 3g today: only the gold difference shows")
    add(yesterday, 5000)
    add(time() - 30, 30000)
    P.choose(view.filters, char)
    P.choose(view.rangeDrop, "Today")
    local sub = plain(P, page.tiles[1].sub:GetText())
    P.expect(sub:find("+2", 1, true) and sub:find("yesterday", 1, true), "the Today tile compares with yesterday", sub)
    P.expect(not sub:find("%", 1, true), "against under 1g the Today tile shows no %", sub)
    P.look("Today without a percent")

    P.step("yesterday reaches 1g of the same sign: the percent shows")
    add(yesterday + 10, 10000)
    sub = plain(P, page.tiles[1].sub:GetText())
    P.expect(sub:find("%", 1, true), "against a real base the Today tile shows a %", sub)

    P.step("the fifth tile is Next move")
    P.click(page.layoutButtons.detailed)
    local title = plain(P, page.tiles[5].label:GetText())
    P.expect(title:find("^NEXT MOVE"), "tile 5 is titled NEXT MOVE", title)
    P.notSee("CHANGE THIS WEEK")
    local tip = P.hover(page.change)
    P.expect(tip and tip:find("^Next moves"), "hovering it titles the tooltip Next moves", tip)
    P.unhover()
    P.size(840, 498)
    title = plain(P, page.tiles[5].label:GetText())
    P.expect(title:find("^NEXT") and not title:find("CHANGE"), "at the smallest window tile 5 reads NEXT", title)
    P.notSee("CHANGE THIS WEEK")
    P.look("Next move tile at the smallest window")

    P.step("24 hours: one bar per hour, hour labels and dated CSV rows")
    P.choose(view.rangeDrop, "24 hours")
    P.click(page.layoutButtons.simple)
    local function axisLabel(pattern)
      for _, draw in ipairs(P.PG.drawList()) do
        if draw.k == "t" and plain(P, draw.s):match(pattern) then return true end
      end
    end
    P.expect(axisLabel("^%d%d:00$"), "the curve's axis labels are hours")
    local col
    for _, c in ipairs({ page.chart.frame:GetChildren() }) do
      for _, bucket in ipairs({ c:GetChildren() }) do
        if bucket:IsVisible() and bucket.i then col = bucket; break end
      end
      if col then break end
    end
    if P.expect(col, "the curve has a bar to hover") then
      tip = P.hover(col)
      P.expect(tip and tip:find("%d%d%d%d%-%d%d%-%d%d %d%d:00") and tip:find("Running total", 1, true),
        "a bar's tooltip names its hour and running total", tip)
      P.unhover()
    end
    P.look("hourly profit curve")
    local dates = exportDates(P, "ledger")
    allMatch(P, dates, HOUR, "the Ledger CSV dates its rows with the hour")

    P.step("7 days: one bar per day")
    P.choose(view.rangeDrop, "7 days")
    P.expect(axisLabel("^%d%d/%d%d$"), "the axis labels are dates")
    dates = exportDates(P, "ledger")
    allMatch(P, dates, DAY, "the Ledger CSV dates its rows by day")

    P.step("AH Gold Gains at 24 hours dates its export with the hour")
    P.choose(view.rangeDrop, "24 hours")
    P.game("an auction sells", function()
      local db = P.db()
      db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = time() - 120, itemName = "Home test item", qty = 1, gross = 5000,
        cut = 0, depositBack = 0, char = char, house = house }
      A.Data.Changed()
    end)
    P.wait(1)
    P.open("market")
    local mv = view.pages.market
    if mv.sel ~= A.Market.GOLD_KEY then mv:Select(A.Market.GOLD_KEY) end
    P.see("AH Gold Gains")
    dates, head = exportDates(P, "market")
    P.expect(head and head:find("^Date,In,Out,Net,Cumulative"), "it is the AH Gold Gains table", head)
    allMatch(P, dates, HOUR, "the AH Gold Gains CSV dates its rows with the hour")
    P.choose(view.rangeDrop, "7 days")
    dates = exportDates(P, "market")
    allMatch(P, dates, DAY, "the AH Gold Gains CSV dates its rows by day at 7 days")
  end,
}
