-- With 24 characters (FAL-639), at the smallest window and the largest text: Net worth (Simple) and Wealth (Detailed)
-- show the rows that fit, and the wheel over them brings every other character into view, with a thumb beside them and
-- Total pinned; the Filters menu of characters stays on the screen (a taller one scrolls); the Gold chart's hover lists
-- the 12 richest and sums the rest; Crafts > Transmutes shows first names in Known by and one name with a count when
-- two do not fit.

local function visible(f) return f and f:IsVisible() end

-- The characters the rows show now, added to seen; the count shown.
local function shownChars(rows, seen)
  local n = 0
  for _, r in ipairs(rows) do
    if visible(r) and r.d and r.d.char then n = n + 1; seen[r.d.char] = true end
  end
  return n
end

local function count(set)
  local n = 0
  for _ in pairs(set) do n = n + 1 end
  return n
end

return {
  name = "fal-639-many-alts",
  title = "A player with 24 characters scrolls Net worth and Wealth, picks a character from a long Filters menu, reads the Gold chart and Known by",
  covers = { "fal-639-many-alts" },
  features = { "How it works", "Goblinomics tools" },
  boot = { pro = false, size = "840x498", text = "largest", alts = 24 },
  run = function(P)
    local A = P.A
    local PG = P.PG
    local view = P.view()
    local lp = view.pages.ledger
    local db = P.db()
    local chars = A.Query.Chars(db, A.Util.Ruleset())
    if not P.expect(#chars >= 24, "the account holds 24 characters", tostring(#chars)) then return end

    for _, layout in ipairs({ "simple", "detailed" }) do
      local label = layout == "simple" and "Net worth" or "Wealth"
      P.step(label .. " (" .. layout .. "): the rows that fit, a thumb, and the wheel brings every character into view")
      P.open("ledger")
      P.click(lp.layoutButtons[layout])
      local box = layout == "simple" and lp.worth or lp.wealth
      local rows, scroll = box.rows, box.scroll
      local totalRow = layout == "simple" and box.panel.totalLabel or box.total
      local seen = {}
      local fit = shownChars(rows, seen)
      if not P.expect(fit > 0 and fit < #chars, label .. " shows the characters that fit, not all " .. #chars, tostring(fit)) then return end
      P.eq(scroll.total, #chars, label .. " counts every character")
      P.expect(visible(scroll.thumb), label .. " shows a thumb beside the rows while characters are hidden")
      if layout == "simple" then
        local t = P.Ids.plain(totalRow:GetText() or "")
        P.expect(t:find("+" .. (#chars - fit), 1, true), "Total says how many characters are not shown", t)
      end
      P.look(label .. " with 24 characters")
      local top0 = totalRow:GetTop()
      for _ = 1, #chars do
        P.wheel(rows[1], -1)
        shownChars(rows, seen)
      end
      P.eq(count(seen), #chars, "the wheel brings every character into view")
      P.expect(math.abs(totalRow:GetTop() - top0) < 0.5, "Total stays put while the rows scroll")
      P.look(label .. " scrolled to the last characters")
      for _ = 1, #chars do P.wheel(rows[1], 1) end
      P.eq(scroll.offset, 0, "the wheel up goes back to the first character")
    end

    P.step("Filters: the list of 24 characters stays on the screen, and its last character can be picked")
    local last = chars[#chars]
    P.click(view.filters)
    local m = PG.menu
    if not P.expect(P.menuOpen(), "the Filters menu opens") then return end
    P.expect(m:GetBottom() >= 0 and m:GetTop() <= PG.SH, "the menu stays on the screen",
      ("%d to %d of %d"):format(m:GetBottom(), m:GetTop(), PG.SH))
    P.pick(last)
    P.eq(A.UI.state.char, last, "the last character is the one picked")
    P.choose(view.filters, "All characters")
    P.eq(A.UI.state.char, nil, "All characters again")

    P.step("Gold chart: the hover lists the 12 richest characters and sums the rest")
    P.open("ledger")
    P.click(lp.chartButtons.gold)
    local col
    for _, e in ipairs(PG.frameOrder()) do
      local f = e.f
      if f.point and f.hw and visible(f) and (not col or f:GetLeft() > col:GetLeft()) then col = f end
    end
    if P.expect(col, "the Gold chart has a day to hover") then
      P.hover(col)
      local tip = P.tooltip() or ""
      P.expect(tip:find("+" .. (#chars - 12) .. " more: ", 1, true), "the hover sums the characters past the 12 richest", tip)
      P.unhover()
    end
    P.click(lp.chartButtons.profit)

    P.step("Crafts > Transmutes, All: Known by shows first names, and one name with a count where two do not fit")
    P.mode(true)
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.cooldownsButton)
    local cl = page.cooldowns
    if not P.expect(visible(cl.frame) and cl:View() == "all", "Transmutes opens at All") then return end
    local list, whoCol = cl.list, nil
    for i, c in ipairs(list.columns) do if c.key == "who" then whoCol = i end end
    local many = 0
    for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
      local d = c.f.data
      if d and d.kind == "known" and d.chars and #d.chars > 2 and c.f.cells then
        many = many + 1
        local fs = c.f.cells[whoCol].fs
        local t = P.Ids.plain(fs:GetText() or "")
        P.expect(t:match("^%S+, %S+ %+%d+$") or t:match("^%S+ %+%d+$"), "Known by names first names and counts the rest", t)
        P.expect(fs:GetUnboundedStringWidth() <= fs:GetWidth() + 0.5, "Known by fits its cell", t)
      end
    end
    P.expect(many > 0, "a recipe known by three or more characters is listed")
    P.look("Transmutes with 24 characters")
  end,
}
