-- Shorter tooltips: an indicator's tip on Market is one idea per line, and the Activity > Other Sessions footer
-- shows its gold-per-hour formula only in Goblinomics.
return {
  name = "fal-lean-text",
  title = "Tooltips read one idea per line; Goblinomics adds the formula to the Sessions footer",
  covers = { "fal-lean-text" },
  features = { "How it works", "Activity" },
  run = function(P)
    local L = P.A.L
    local FORMULA = L["Gold per hour = (looted gold + items at market - repairs) / hours"]
    -- The Sessions footer line as the player reads it: "<n> sessions    Net <x>    <hours>[    <formula>]".
    local function footerText() return P.text():match("%d+ sessions    Net [^\n]*") or "" end

    P.step("hover the BB 20 indicator on a Market item")
    P.mode(false)
    P.open("market")
    local mv = P.view().pages.market
    local item
    for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" then item = r; break end end
    if not P.expect(item, "the watchlist has an item") then return end
    P.click({ text = item.displayName, within = mv.results.frame })
    P.hover(mv.detail.toggles.bb)
    -- P.tooltip() flattens line breaks; the mock tooltip keeps the raw text. Its first line is the indicator's own
    -- tip (the chip help follows it).
    local first = GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1]
    local tip = first and first.text or ""
    local lines = {}
    for line in tip:gmatch("[^\n]+") do lines[#lines + 1] = line end
    P.eq(#lines, 3, "the BB 20 tip has three lines: " .. tip:gsub("\n", " / "))
    P.eq(lines[1], "Bollinger bands: the 20-day average, plus and minus 2 standard deviations.", "line 1 says what the band is")
    P.eq(lines[2], "Near the top: expensive. Near the bottom: cheap.", "line 2 says how to read it")
    P.eq(lines[3], "A wide band: a volatile price.", "line 3 says what its width means")
    P.look("BB 20 tooltip", { P.window() })
    P.unhover()

    P.step("Ledger mode: the Sessions footer has no formula")
    P.open("activity")
    local pg = P.view().pages.activity
    P.click(pg.viewButtons.other)
    if not pg.other.sessionsOn then P.click(pg.other.toggle) end
    P.expect(pg.other.sessionsOn, "the Sessions button opens the sessions list")
    local footer = footerText()
    P.expect(footer:find("^%d+ sessions    Net "), "the footer counts sessions and their net: " .. footer)
    P.expect(not footer:find(FORMULA, 1, true), "Ledger mode keeps the formula out of the footer: " .. footer)
    P.notSee("Gold per hour =", "Ledger mode shows no formula on the page")

    P.step("Goblinomics: the same footer adds the formula")
    P.mode(true)
    P.eq(P.view().page, "activity", "switching modes stays on Activity")
    P.expect(pg.other.sessionsOn, "Sessions stays open through the mode switch")
    local gob = footerText()
    P.eq(gob, footer .. "    " .. FORMULA, "Goblinomics appends the formula to the same footer")
    P.see(FORMULA, "the formula is on screen")
    P.look("Goblinomics Sessions footer", { P.window() })

    P.mode(false)
    P.eq(footerText(), footer, "back in Ledger mode the formula goes away")
    P.click(pg.other.toggle)
  end,
}
