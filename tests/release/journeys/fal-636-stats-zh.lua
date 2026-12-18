-- FAL-636: Stats reads right in every client language. The Overview Streak cell's second line says something other
-- than its label (zhCN drew "连续 / 5 天 / 连续"), and no two Stats sections share a name. Runs in each locale.
local function squeeze(t) return ((t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", "")) end

return {
  name = "fal-636-stats-zh",
  title = "A player reading Stats in their own language finds distinct section names and a Streak cell that reads",
  covers = { "fal-636-stats-zh" },
  features = { "Stats" },
  boot = { pro = true },
  run = function(P)
    local A, L = P.A, P.A.L
    P.wait(3.5)
    P.step("Stats: every section in the list has a name of its own")
    P.open("stats")
    local page = P.view().pages.stats
    local seen = {}
    for key, row in pairs(page.rows) do
      local name = squeeze(row.name:GetText())
      P.expect(name ~= "", key .. " has a name")
      P.expect(not seen[name], "the sections " .. key .. " and " .. tostring(seen[name]) .. " share the name " .. name)
      seen[name] = key
    end

    P.step("Overview: the Streak cell's second line is not its label again")
    P.click(page.rows.overview)
    P.eq(page.section, "overview", "Overview opens")
    P.expect(squeeze(L["Streak"]) ~= squeeze(L["in a row"]), "Streak and its second line are different words: " .. L["Streak"])
    local text = squeeze(P.text()):upper() -- cell labels draw in capitals
    P.expect(text:find(squeeze(L["Streak"]):upper(), 1, true), "the Streak cell is on screen")
    P.expect(text:find(squeeze(L["in a row"]):upper(), 1, true), "the Streak cell's second line is on screen")
    P.look("Overview streak")
  end,
}
