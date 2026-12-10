-- The release test's report (Markdown) and its one-line summary.
local Report = {}

local function shape(msg) return ((msg or ""):gsub("%d+", "#")) end
local function cmd(s) local p = io.popen(s); local r = p:read("*a") or ""; p:close(); return (r:gsub("%s+$", "")) end
local function code(s) return "```\n" .. (s or ""):gsub("```", "'''") .. "\n```\n" end

function Report.coverage(c)
  local out = {}
  local function w(s) out[#out + 1] = s end
  w("## Changelog coverage\n")
  w("| Fragment | Section | Journeys |\n| --- | --- | --- |")
  for _, f in ipairs(c.fragments) do
    local js = c.byFragment[f.slug]
    w(string.format("| %s | %s | %s |", f.slug, f.section,
      js and table.concat(js, ", ") or (f.section == "contributors" and "not needed (contributors)" or "**none**")))
  end
  w("")
  if #c.uncovered > 0 then
    w("### Fragments without a journey\n")
    w("Write a journey in tests/release/journeys/ that tests each of these and names it in `covers`:\n")
    for _, f in ipairs(c.uncovered) do w("- `" .. f.slug .. "` (" .. f.section .. "): " .. f.subject) end
    w("")
  end
  for _, e in ipairs(c.errors or {}) do w("- **" .. e .. "**") end
  w("## Feature coverage (docs/features.md)\n")
  for _, h in ipairs(c.features) do
    local js = c.byFeature[h]
    w("- " .. h .. ": " .. (js and (#js .. " journeys") or "**no journey**"))
  end
  for _, u in ipairs(c.unknownFeatures) do w("- journey `" .. u[1] .. "` names `" .. u[2] .. "`, not a heading in docs/features.md") end
  w("")
  return table.concat(out, "\n") .. "\n"
end

-- ctx: { units, findings, coverage, stale, lua, out, seconds, quick, known, jobs }
function Report.build(ctx)
  local out = {}
  local function w(s) out[#out + 1] = s end
  local groups, order = {}, {}
  local newFails, warns, knownN, crashes, skipped = 0, 0, 0, 0, {}
  for _, x in ipairs(ctx.findings) do
    if x.known then knownN = knownN + 1 end
    local key = (x.known and "K" or x.severity) .. "\0" .. x.kind .. "\0" .. shape(x.msg)
    local g = groups[key]
    if not g then
      g = { first = x, count = 0, units = {}, unitSeen = {}, known = x.known, severity = x.severity, kind = x.kind }
      groups[key] = g; order[#order + 1] = g
    end
    g.count = g.count + 1
    if not g.unitSeen[x.unit] then g.unitSeen[x.unit] = true; g.units[#g.units + 1] = x.unit end
    if x.severity == "fail" and not x.known then newFails = newFails + 1 end
    if x.severity ~= "fail" and not x.known then warns = warns + 1 end
    if x.kind == "crash" then crashes = crashes + 1 end
  end
  for _, u in ipairs(ctx.units) do if u.skip then skipped[#skipped + 1] = u end end
  local c = ctx.coverage
  local covOk = not ctx.checkCoverage or (#(c.errors or {}) == 0 and #c.uncovered == 0 and #c.missingFeatures == 0 and #c.unknownFeatures == 0)
  local pass = #ctx.units > 0 and newFails == 0 and covOk and #ctx.stale == 0
  local newGroups = 0
  for _, g in ipairs(order) do if g.severity == "fail" and not g.known then newGroups = newGroups + 1 end end
  local summary = string.format("%s: %d units in %d s, %d new problems (%d kinds), %d warnings, %d known, %d fragments without a journey%s",
    pass and "PASS" or "FAIL", #ctx.units, ctx.seconds, newFails, newGroups, warns, knownN, #c.uncovered,
    #ctx.stale > 0 and (", " .. #ctx.stale .. " stale known entries") or "")

  w("# Release test report\n")
  w(string.format("- Result: **%s**", pass and "PASS" or "FAIL"))
  w("- Commit: " .. cmd("git rev-parse --short HEAD") .. " on " .. cmd("git rev-parse --abbrev-ref HEAD") .. " (" ..
    cmd("git describe --tags --always 2>/dev/null") .. ")")
  w("- Interpreter: " .. ctx.lua .. ", " .. ctx.jobs .. " at once" .. (ctx.quick and ", quick run" or ", full run"))
  w(string.format("- %d units in %d s; %s", #ctx.units, ctx.seconds, summary))
  w("- Date: " .. os.date("%Y-%m-%d %H:%M"))
  w("")

  w("## Suites\n")
  w("| Suite | Units | With problems | Actions | Seconds |\n| --- | --- | --- | --- | --- |")
  local suites, sorder = {}, {}
  for _, u in ipairs(ctx.units) do
    local s = suites[u.suite]
    if not s then s = { n = 0, bad = 0, steps = 0, secs = 0 }; suites[u.suite] = s; sorder[#sorder + 1] = u.suite end
    s.n = s.n + 1
    s.secs = s.secs + (u.seconds or 0)
    s.steps = s.steps + (tonumber(u.stat and u.stat.steps) or 0)
    for _, x in ipairs(u.findings or {}) do if x.severity == "fail" and not x.known then s.bad = s.bad + 1; break end end
  end
  for _, name in ipairs(sorder) do
    local s = suites[name]
    w(string.format("| %s | %d | %d | %d | %d |", name, s.n, s.bad, s.steps, s.secs))
  end
  w("")

  local function group(g)
    local x = g.first
    w(string.format("### %s: %s", g.kind, (x.msg or ""):sub(1, 160):gsub("\n", " ")))
    w("")
    w(string.format("- %d times in %d units: %s%s", g.count, #g.units, table.concat(g.units, ", ", 1, math.min(#g.units, 6)),
      #g.units > 6 and ", ..." or ""))
    w("- First at: " .. (x.where or ""))
    if x.known then w("- Known: " .. x.known.ticket .. (x.known.note and (" (" .. x.known.note .. ")") or "")) end
    if x.u and x.u.repro then w("- Repro: `" .. x.u.repro .. "`") end
    if x.detail and x.detail ~= "" then w(""); w(code(x.detail:sub(1, 1200))) end
    if x.u and x.u.trace and #x.u.trace > 0 and x.severity == "fail" and not x.known then
      local tail = {}
      local stepName = (x.where or ""):match("^[^>]+> ([^>]+)")
      for i, line in ipairs(x.u.trace) do
        if stepName and line:find(stepName, 1, true) then
          for k = math.max(1, i - 4), math.min(#x.u.trace, i + 1) do tail[#tail + 1] = x.u.trace[k] end
          break
        end
      end
      if #tail > 0 then w("Steps around it:"); w(code(table.concat(tail, "\n"))) end
    end
    w("")
  end

  w("## New problems\n")
  if newGroups == 0 then w("None.\n") end
  for _, g in ipairs(order) do if g.severity == "fail" and not g.known then group(g) end end

  if #(c.errors or {}) > 0 or #c.uncovered > 0 or #c.missingFeatures > 0 or #c.unknownFeatures > 0 then
    w("## Coverage gaps\n")
    for _, e in ipairs(c.errors or {}) do w("- " .. e) end
    for _, f in ipairs(c.uncovered) do
      w("- `" .. f.slug .. "` has no journey. The fragment says:")
      w(""); w(code(f.text))
    end
    for _, h in ipairs(c.missingFeatures) do w("- docs/features.md section \"" .. h .. "\" has no journey") end
    for _, u in ipairs(c.unknownFeatures) do w("- journey `" .. u[1] .. "` names feature `" .. u[2] .. "`, not in docs/features.md") end
    w("")
  end

  if #ctx.stale > 0 then
    w("## Stale known entries\n")
    w("Nothing matched these entries of tests/release/known.lua this run: the bug looks fixed. Check the ticket and delete the entry.\n")
    for _, k in ipairs(ctx.stale) do w("- " .. k.ticket .. ": " .. (k.kind or "any") .. " `" .. k.match .. "`") end
    w("")
  end

  local shr = {}
  for _, u in ipairs(ctx.units) do if u.shrunk then shr[#shr + 1] = u end end
  if #shr > 0 then
    w("## Monkey walks, cut down\n")
    w("Each failing random walk replayed with fewer actions while the problem still showed. Paste one into a journey to keep it as a regression test.\n")
    for _, u in ipairs(shr) do
      local s = u.shrunk
      w("### " .. u.id .. " (" .. (u.boot or "") .. "): " .. s.finding.kind .. " " .. (s.finding.msg or ""):sub(1, 120))
      w("")
      if s.acts then
        w(#s.acts .. " of " .. #u.acts .. " actions:\n")
        w("```lua\n" .. table.concat(s.code, "\n") .. "\n```\n")
      else
        w(s.why .. "\n")
      end
    end
  end

  w("## Warnings\n")
  local nw = 0
  for _, g in ipairs(order) do
    if g.severity ~= "fail" and not g.known then
      nw = nw + 1
      w(string.format("- %s: %s (%d times, %d units; first %s)", g.kind, (g.first.msg or ""):sub(1, 140):gsub("\n", " "), g.count,
        #g.units, g.first.where or ""))
    end
  end
  if nw == 0 then w("None.") end
  w("")

  w("## Known problems\n")
  local nk = 0
  for _, g in ipairs(order) do
    if g.known then
      nk = nk + 1
      w(string.format("- %s %s: %s (%d times)", g.known.ticket, g.kind, (g.first.msg or ""):sub(1, 140), g.count))
    end
  end
  if nk == 0 then w("None.") end
  w("")

  w(Report.coverage(c))

  local times = {}
  for _, u in ipairs(ctx.units) do for _, t in ipairs(u.times or {}) do times[#times + 1] = t end end
  table.sort(times, function(a, b) return a[1] > b[1] end)
  w("## Slowest steps (CPU ms)\n")
  for i = 1, math.min(15, #times) do w(string.format("- %d ms: %s", times[i][1], times[i][2])) end
  if #times == 0 then w("None over 50 ms.") end
  w("")

  for _, u in ipairs(ctx.units) do
    if u.suite == "soak" and u.stats then
      w("## Long session (" .. u.id .. ")\n")
      for _, s in ipairs(u.stats) do if s[1]:find("^cycle") or s[1] == "growth_per_cycle" then w("- " .. s[1] .. ": " .. s[2]) end end
      w("")
    end
  end

  if #skipped > 0 then
    w("## Skipped\n")
    for _, u in ipairs(skipped) do w("- " .. u.id .. ": " .. u.skip) end
    w("")
  end
  w("Unit output: " .. ctx.out .. "/units/ (`<n>.out` lines: FIND, TRACE, STAT; `<n>.sh` the commands).")
  return table.concat(out, "\n") .. "\n", summary
end

return Report
