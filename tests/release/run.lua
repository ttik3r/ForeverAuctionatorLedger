-- The release test: a simulated player walks the add-on on the playground mock before each release (on next, never
-- on a pull request: a full run takes a while). See skills/agb-release-test/SKILL.md.
--
--   lua5.1 tests/release/run.lua                 full run (journeys, click sweep, tours, monkeys, soak)
--   lua5.1 tests/release/run.lua --quick         a smaller run (a few minutes)
--   lua5.1 tests/release/run.lua --coverage      only: does every changelog fragment have a journey?
--   lua5.1 tests/release/run.lua --list          the units a run would start
-- Options:
--   --suite journeys,sweep,tour,monkey,soak     the suites to run (default: all)
--   --only <pattern,...>                         units whose id matches one of the Lua patterns ("journey:mail", "@stone")
--   --lua <interpreter>                          for the units (default $LUA or lua5.1)
--   -j <n>                                       units at once (default: CPUs - 1)
--   --monkeys <n> --steps <n> --seed <n>         monkey count, actions each, first seed
--   --skins a,b --locales a,b                    sweep skins, tour locales
--   --no-shrink                                  do not cut failing monkey walks down
--   --out <dir>                                  where the report goes (default .release-test/<time>-<lua>)
-- Exit status: 0 nothing new found, 1 problems (new findings, uncovered fragments, stale known entries), 2 usage.
io.stdout:setvbuf("line")
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local Coverage = dofile("tests/release/engine/coverage.lua")
local Report = dofile("tests/release/engine/report.lua")

local SKINS = { "stone", "blizzard", "terminal", "ellesmere" }
local LOCALES = { "enUS", "esES", "ruRU", "zhCN", "zhTW" }

local SUITES = { "journeys", "sweep", "tour", "monkey", "soak" }
local O = { suites = {}, shrink = true }
do
  local function usage(msg) io.stderr:write(msg .. " (--help)\n"); os.exit(2) end
  local i = 1
  local function val()
    i = i + 1
    if arg[i] == nil then usage("option " .. arg[i - 1] .. " needs a value") end
    return arg[i]
  end
  local function count(opt, min)
    local v = val()
    local n = v:match("^%d+$") and tonumber(v)
    if not n or n < min then usage(opt .. " needs a whole number of at least " .. min .. ", not '" .. v .. "'") end
    return n
  end
  local function names(opt, allowed)
    local v, list, seen = val(), {}, {}
    for s in v:gmatch("[^,]+") do
      if allowed then
        local known
        for _, a in ipairs(allowed) do if a == s then known = true end end
        if not known then usage("unknown " .. opt:gsub("^%-%-", "") .. " '" .. s .. "' (one of " .. table.concat(allowed, ", ") .. ")") end
      end
      if not seen[s] then seen[s] = true; list[#list + 1] = s end
    end
    if #list == 0 then usage(opt .. " needs at least one name") end
    return list
  end
  local suitesGiven
  while i <= #arg do
    local a = arg[i]
    if a == "--quick" then O.quick = true
    elseif a == "--coverage" then O.coverageOnly = true
    elseif a == "--list" then O.list = true
    elseif a == "--suite" then suitesGiven = names(a, SUITES)
    elseif a == "--only" then
      O.only = names(a)
      for _, p in ipairs(O.only) do
        if not pcall(string.find, "", p) then usage("--only: '" .. p .. "' is not a valid Lua pattern") end
      end
    elseif a == "--lua" then O.lua = val(); if O.lua == "" then usage("--lua needs an interpreter") end
    elseif a == "-j" then O.jobs = count(a, 1)
    elseif a == "--monkeys" then O.monkeys = count(a, 1)
    elseif a == "--steps" then O.steps = count(a, 1)
    elseif a == "--seed" then O.seed = count(a, 0)
    elseif a == "--skins" then O.skins = names(a, SKINS)
    elseif a == "--locales" then O.locales = names(a, LOCALES)
    elseif a == "--no-shrink" then O.shrink = false
    elseif a == "--out" then O.out = val(); if O.out == "" then usage("--out needs a directory") end
    elseif a == "-h" or a == "--help" then
      print((((__read("tests/release/run.lua") or ""):match("^(.-)\nio%.stdout") or ""):gsub("%-%- ?", "")))
      os.exit(0)
    else
      usage("unknown option " .. a)
    end
    i = i + 1
  end
  for _, s in ipairs(suitesGiven or SUITES) do O.suites[s] = true end
end
local LUA = O.lua or os.getenv("LUA") or "lua5.1"
local function sh(s) return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'" end
local function run(cmd)
  local p = io.popen(cmd)
  local s = p:read("*a"); p:close(); return s
end
local function cpus()
  local n = tonumber((run("sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null"):match("%d+")))
  return math.max(1, (n or 2) - 1)
end
local JOBS = O.jobs or cpus()
local t0 = os.time()

local function unescape(s)
  return (s:gsub("\\(.)", function(c) if c == "n" then return "\n" elseif c == "t" then return "\t" end return c end))
end
local function fields(line)
  local t = {}
  for part in (line .. "\t"):gmatch("(.-)\t") do t[#t + 1] = unescape(part) end
  return t
end

-- ---------------------------------------------------------------- what there is to run
local listing = run(sh(LUA) .. " tests/release/engine/child.lua list all 2>&1")
local journeys, states, listProblems = {}, {}, {}
for line in listing:gmatch("[^\n]+") do
  local f = fields(line)
  if f[1] == "ITEM" and f[2] == "journey" then
    local covers, features = {}, {}
    for s in (f[5] or ""):gmatch("[^,]+") do covers[#covers + 1] = s end
    for s in (f[6] or ""):gmatch("[^|]+") do features[#features + 1] = s end
    journeys[#journeys + 1] = { name = f[3], phases = tonumber(f[4]) or 1, covers = covers, features = features,
      file = f[7], title = f[8], tz = f[9] ~= "" and f[9] or nil }
  elseif f[1] == "ITEM" and f[2] == "state" then
    states[#states + 1] = f[3]
  elseif f[1] == "FIND" then
    listProblems[#listProblems + 1] = { kind = f[2], severity = f[3], where = f[4], msg = f[5], detail = f[6], unit = "list" }
  end
end
if not listing:find("\nEND") and not listing:find("^END") then
  io.stderr:write("the unit list failed:\n" .. listing:sub(-3000) .. "\n")
  os.exit(1)
end

if #journeys == 0 then
  listProblems[#listProblems + 1] = { kind = "engine", severity = "fail", where = "list", msg = "no journeys were listed",
    detail = listing:sub(-1500), unit = "list" }
end
local coverage = Coverage.check(journeys)
local function listFailures()
  local n = 0
  for _, p in ipairs(listProblems) do
    if p.severity == "fail" then
      n = n + 1
      io.stderr:write(string.format("unit list: %s: %s: %s\n", p.kind or "?", p.where or "", p.msg or ""))
    end
  end
  return n
end
if O.coverageOnly then
  io.write(Report.coverage(coverage))
  os.exit((Coverage.ok(coverage) and listFailures() == 0) and 0 or 1)
end

-- ---------------------------------------------------------------- the plan
-- A unit: { id, suite, cmds = { shell command, ... } } run in order in one shell; each command is one child process.
local units, planned = {}, {}
-- A command is { kind, name, args, locale, tz }; "@DB<n>" in an argument is the unit's n-th saved-data file, put in by
-- render (db) before the argument is quoted.
local function child(kind, name, args, locale, tz)
  return { kind = kind, name = name, args = args or {}, locale = locale, tz = tz }
end
local function render(c, db)
  local parts = {}
  if c.tz then parts[#parts + 1] = "TZ=" .. sh(c.tz) end
  if c.locale and c.locale ~= "enUS" then parts[#parts + 1] = "AGB_LOCALE=" .. sh(c.locale) end
  parts[#parts + 1] = sh(LUA) .. " tests/release/engine/child.lua " .. sh(c.kind) .. " " .. sh(c.name)
  for _, a in ipairs(c.args) do parts[#parts + 1] = sh((a:gsub("@DB(%d+)", db))) end
  return table.concat(parts, " ")
end
local function add(u)
  planned[u.suite] = (planned[u.suite] or 0) + 1
  local ok = not O.only
  for _, p in ipairs(O.only or {}) do if u.id:find(p) then ok = true; O.onlyHit[p] = true end end
  if ok then units[#units + 1] = u end
end
O.onlyHit = {}

-- Journeys whose answers depend on the client language run once more in each locale (the default run is enUS).
local LOCALIZED = { ["help-and-links"] = true, ["settings-check-wrap"] = true, ["stats-crafts-per-hour"] = true,
  ["stats-fees-bars"] = true, ["stats-capital-width"] = true,
  ["agb-de-helper-layout"] = true, ["agb-517-plan-cooldown-names"] = true, ["agb-636-stats-zh"] = true }

local function journeyUnit(j, locale)
  local u = { id = "journey:" .. j.name .. (locale and ("@" .. locale) or ""), suite = "journeys", cmds = {}, phases = j.phases }
  for p = 1, j.phases do
    local args = { "phase=" .. p }
    if p > 1 then args[#args + 1] = "db=@DB" .. (p - 1) end
    if p < j.phases then args[#args + 1] = "savedb=@DB" .. p end
    u.cmds[#u.cmds + 1] = child("journey", j.name, args, locale, j.tz)
  end
  add(u)
end
if O.suites.journeys then
  for _, j in ipairs(journeys) do
    journeyUnit(j)
    if LOCALIZED[j.name] then
      for _, loc in ipairs(O.locales or LOCALES) do if loc ~= "enUS" then journeyUnit(j, loc) end end
    end
  end
end
if O.suites.sweep then
  local cells = {}
  for _, skin in ipairs(O.skins or (O.quick and { "stone" } or SKINS)) do cells[#cells + 1] = { skin, "960x588", "normal" } end
  if not O.quick and not O.skins then cells[#cells + 1] = { "stone", "840x498", "largest" } end
  for _, s in ipairs(states) do
    for _, c in ipairs(cells) do
      add({ id = string.format("sweep:%s@%s/%s/%s", s, c[1], c[2], c[3]), suite = "sweep",
        cmds = { child("sweep", s, { "skin=" .. c[1], "size=" .. c[2], "text=" .. c[3] }) } })
    end
  end
end
if O.suites.tour then
  local tours = {}
  local seeds = O.quick and { 1 } or { 1, 2, 3, 7 }
  for _, seed in ipairs(seeds) do tours[#tours + 1] = { "seed" .. seed, { "seed=" .. seed } } end
  tours[#tours + 1] = { "fresh-install", { "data=empty" } }
  if not O.quick then
    tours[#tours + 1] = { "small-largest", { "size=840x498", "text=largest" } }
    for _, skin in ipairs(SKINS) do
      if skin ~= "stone" then tours[#tours + 1] = { "skin-" .. skin, { "skin=" .. skin } } end
    end
    tours[#tours + 1] = { "saves", { "data=real" } }
  end
  for _, t in ipairs(tours) do add({ id = "tour:" .. t[1], suite = "tour", cmds = { child("tour", t[1], t[2]) } }) end
  for _, loc in ipairs(O.locales or LOCALES) do
    if loc ~= "enUS" then
      add({ id = "tour:locale-" .. loc, suite = "tour", cmds = { child("tour", "locale-" .. loc, { "seed=1" }, loc) } })
      if not O.quick then
        add({ id = "tour:locale-" .. loc .. "-small", suite = "tour",
          cmds = { child("tour", "locale-" .. loc .. "-small", { "size=840x498", "text=largest" }, loc) } })
      end
    end
  end
end
if O.suites.monkey then
  local n = O.monkeys or (O.quick and 4 or 20)
  local steps = O.steps or (O.quick and 150 or 400)
  local first = O.seed or 1
  for s = first, first + n - 1 do
    add({ id = "monkey:" .. s, suite = "monkey", seed = s, cmds = { child("monkey", s, { "steps=" .. steps }) } })
  end
end
if O.suites.soak then
  add({ id = "soak:session", suite = "soak", cmds = { child("soak", "session", { "cycles=" .. (O.quick and 4 or 8) }) } })
end

-- A suite that was asked for and planned nothing, or a pattern that matched nothing, is a run that tests nothing.
local planErrors = {}
for _, s in ipairs(SUITES) do
  if O.suites[s] and (planned[s] or 0) == 0 then planErrors[#planErrors + 1] = "the " .. s .. " suite has no units" end
end
for _, p in ipairs(O.only or {}) do
  if not O.onlyHit[p] then planErrors[#planErrors + 1] = "--only " .. p .. " matches no unit" end
end
if #units == 0 then planErrors[#planErrors + 1] = "nothing to run" end
if #planErrors > 0 then
  io.stderr:write("release test: " .. table.concat(planErrors, "; ") .. "\n")
  os.exit(1)
end

if O.list then
  for _, u in ipairs(units) do print(u.id) end
  print(#units .. " units")
  os.exit(listFailures() == 0 and 0 or 1)
end

-- ---------------------------------------------------------------- running them
-- true when path exists and is not an empty directory: a report must never land in, or overwrite, what is there
local function inUse(path)
  local q = sh(path)
  return run("[ -e " .. q .. " ] && ! { [ -d " .. q .. ' ] && [ -z "$(ls -A ' .. q .. ')" ]; } && echo busy'):find("busy") ~= nil
end
local OUT
if O.out then
  OUT = (O.out:gsub("/+$", ""))
  if inUse(OUT) then
    io.stderr:write("release test: " .. OUT .. " already exists and is not empty; pick a new --out directory (nothing was changed)\n")
    os.exit(2)
  end
else
  local base = ".release-test/" .. os.date("%Y%m%d-%H%M%S") .. "-" .. ((LUA:match("[^/]+$") or "lua"):gsub("[^%w._-]", "_"))
  OUT = base
  local n = 1
  while inUse(OUT) do n = n + 1; OUT = base .. "-" .. n end
end
os.execute("mkdir -p " .. sh(OUT .. "/units"))
local UNITS = OUT .. "/units/"
local TIMEOUT = 900

local CWD = (run("pwd"):gsub("\n+$", ""))
local function launch(n, u)
  local base = UNITS .. n
  u.base = base
  local lines = { "cd " .. sh(CWD), "echo $$ > " .. sh(base .. ".pid"), "rc=0" }
  for _, c in ipairs(u.cmds) do
    local cmd = render(c, function(i) return base .. "." .. i .. ".db" end)
    lines[#lines + 1] = cmd .. " >> " .. sh(base .. ".out") .. " 2>> " .. sh(base .. ".err") .. " || rc=$?"
  end
  lines[#lines + 1] = "echo $rc > " .. sh(base .. ".rc.tmp") .. " && mv " .. sh(base .. ".rc.tmp") .. " " .. sh(base .. ".rc")
  local f = assert(io.open(base .. ".sh", "w"))
  f:write(table.concat(lines, "\n"), "\n"); f:close()
  os.execute("sh " .. sh(base .. ".sh") .. " > /dev/null 2>&1 &")
  u.started = os.time()
end

local function exists(path) local f = io.open(path, "r"); if f then f:close(); return true end end

local function parse(u)
  u.findings, u.stats, u.times, u.acts, u.trace, u.ends, u.skip = {}, {}, {}, {}, {}, 0, nil
  local f = io.open(u.base .. ".out", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  for line in text:gmatch("[^\n]+") do
    local r = fields(line)
    local k = r[1]
    if k == "FIND" then
      u.findings[#u.findings + 1] = { kind = r[2], severity = r[3], where = r[4], msg = r[5], detail = r[6], unit = u.id }
    elseif k == "TRACE" then u.trace[#u.trace + 1] = r[2]
    elseif k == "STAT" then
      u.stats[#u.stats + 1] = { r[2], r[3] }
      u.stat = u.stat or {}
      u.stat[r[2]] = r[3]
    elseif k == "TIME" then u.times[#u.times + 1] = { tonumber(r[2]) or 0, r[3], u.id }
    elseif k == "ACT" then u.acts[#u.acts + 1] = r[3]
    elseif k == "BOOT" then u.boot = r[2]
    elseif k == "SKIP" then u.skip = r[2]
    elseif k == "END" then u.ends = u.ends + 1
    end
  end
  local ef = io.open(u.base .. ".err", "r")
  u.stderr = ef and ef:read("*a") or ""
  if ef then ef:close() end
  local rf = io.open(u.base .. ".rc", "r")
  local rc = rf and tonumber(rf:read("*a"):match("%d+"))
  if rf then rf:close() end
  u.rc = rc
  local why
  if u.timedOut then why = "the unit ran over " .. TIMEOUT .. " s and was stopped"
  elseif u.neverStarted then why = "the unit's process never started"
  elseif not rc then why = "the unit left no exit status"
  elseif rc ~= 0 then why = "the unit's process exited with status " .. rc
  elseif u.ends < #u.cmds then why = "the unit's process stopped without finishing" end
  if why then
    u.findings[#u.findings + 1] = { kind = "crash", severity = "fail", where = u.id, msg = why,
      detail = u.stderr:sub(-1500), unit = u.id }
  elseif u.stderr ~= "" then
    u.findings[#u.findings + 1] = { kind = "stderr", severity = "warn", where = u.id,
      msg = "the unit wrote to stderr", detail = u.stderr:sub(-1500), unit = u.id }
  end
end

local total, done, running, nextUnit = #units, 0, {}, 1
print(string.format("release test: %d units, %d at once, %s, report in %s", total, JOBS, LUA, OUT))
local lastShown, lastPoll = 0, os.time()
while done < total do
  while #running < JOBS and nextUnit <= total do
    launch(nextUnit, units[nextUnit])
    running[#running + 1] = units[nextUnit]
    nextUnit = nextUnit + 1
  end
  os.execute("sleep 0.2")
  -- A Mac asleep freezes the units and this loop alike while the clock runs on: a gap far past one poll is that
  -- sleep, and is not held against the running units' time limit.
  local now = os.time()
  if now - lastPoll > 60 then
    for _, u in ipairs(running) do u.started = u.started + (now - lastPoll) end
  end
  lastPoll = now
  for i = #running, 1, -1 do
    local u = running[i]
    local finished = exists(u.base .. ".rc")
    if not finished then
      local pf = io.open(u.base .. ".pid", "r")
      local pid = pf and pf:read("*l"); if pf then pf:close() end
      pid = pid and pid:match("^%d+$")
      if os.time() - u.started > TIMEOUT then
        -- the children first: once the shell is gone they belong to init and pgrep -P no longer finds them
        if pid then os.execute("kids=$(pgrep -P " .. pid .. " 2>/dev/null); grand=$(for k in $kids; do pgrep -P $k; done 2>/dev/null); kill " ..
          pid .. " $kids $grand 2>/dev/null") end
        u.timedOut, finished = true, true
      elseif not pid and os.time() - u.started > 30 then
        u.neverStarted, finished = true, true
      end
    end
    if finished then
      table.remove(running, i)
      u.seconds = os.time() - u.started
      parse(u)
      done = done + 1
      local fails = 0
      for _, x in ipairs(u.findings) do if x.severity == "fail" then fails = fails + 1 end end
      if fails > 0 or os.time() - lastShown >= 10 or done == total then
        print(string.format("[%d/%d] %s%s", done, total, u.id, fails > 0 and ("  " .. fails .. " problem(s)") or ""))
        lastShown = os.time()
      end
    end
  end
end

-- ---------------------------------------------------------------- what was found
local known = dofile("tests/release/known.lua")
local function knownFor(x)
  for _, k in ipairs(known) do
    if (not k.kind or k.kind == x.kind) and (x.msg or ""):find(k.match) and (not k.where or (x.where or ""):find(k.where)) then
      return k
    end
  end
end

local all = {}
for _, p in ipairs(listProblems) do all[#all + 1] = p end
for _, u in ipairs(units) do for _, x in ipairs(u.findings) do x.u = u; all[#all + 1] = x end end
for _, x in ipairs(all) do
  local k = knownFor(x)
  if k then x.known = k; k.hits = (k.hits or 0) + 1 end
end

-- Cuts a failing monkey walk down to the actions that still make the same problem: first up to the action where it
-- showed, then halves and quarters left out while it still shows (delta debugging), within a budget of replays.
local Actions = dofile("tests/release/engine/actions.lua")
local function shape(msg) return (msg or ""):gsub("%d+", "#") end
local function replay(u, acts, want)
  local file = u.base .. ".replay"
  local f = io.open(file, "w")
  for _, a in ipairs(acts) do f:write(a, "\n") end
  f:close()
  local args = {}
  for kv in (u.boot or ""):gmatch("%S+") do args[#args + 1] = kv end
  local out = run(render(child("replay", file, args), function(i) return i end) .. " 2>/dev/null")
  for line in out:gmatch("[^\n]+") do
    local r = fields(line)
    if r[1] == "FIND" and r[2] == want.kind and shape(r[5]) == shape(want.msg) then return true end
  end
  return false
end
local function shrink(u, want)
  local n = tonumber((want.where or ""):match("act (%d+)")) or #u.acts
  local acts = {}
  for i = 1, math.min(n, #u.acts) do acts[i] = u.acts[i] end
  local budget = 48
  local function test(list) budget = budget - 1; return replay(u, list, want) end
  if not test(acts) then return nil, "the problem did not show again on a replay (it depends on more than the actions)" end
  local chunks = 2
  while #acts >= 2 and budget > 0 do
    local size = math.ceil(#acts / chunks)
    local cut = false
    for start = 1, #acts, size do
      if budget <= 0 then break end
      local rest = {}
      for i, a in ipairs(acts) do if i < start or i >= start + size then rest[#rest + 1] = a end end
      if #rest > 0 and test(rest) then acts, chunks, cut = rest, math.max(chunks - 1, 2), true; break end
    end
    if not cut then
      if chunks >= #acts then break end
      chunks = math.min(#acts, chunks * 2)
    end
  end
  return acts
end

if O.shrink then
  for _, u in ipairs(units) do
    if u.suite == "monkey" then
      for _, x in ipairs(u.findings) do
        if x.severity == "fail" and not x.known and x.kind ~= "crash" then
          print("shrinking " .. u.id .. ": " .. x.kind .. " " .. (x.msg or ""):sub(1, 80))
          local acts, why = shrink(u, x)
          u.shrunk = { finding = x, acts = acts, why = why, code = {} }
          for _, a in ipairs(acts or {}) do
            local d = Actions.decode(a)
            u.shrunk.code[#u.shrunk.code + 1] = d and Actions.code(d) or ("-- " .. a)
          end
          break
        end
      end
    end
  end
end

-- the repro command for each unit
for _, u in ipairs(units) do
  local cmds = {}
  for _, c in ipairs(u.cmds) do cmds[#cmds + 1] = render(c, function(i) return "/tmp/agb-release." .. i .. ".db" end) end
  u.repro = table.concat(cmds, " && ")
end

local stale = {}
-- Known entries are only judged stale by a full run: every suite, the default skins, locales and monkeys.
local full = not O.quick and not O.only and not O.skins and not O.locales and not O.monkeys and not O.steps and not O.seed
for _, s in ipairs(SUITES) do if not O.suites[s] then full = false end end
if full then
  for _, k in ipairs(known) do if not k.hits then stale[#stale + 1] = k end end
end

local md, summary = Report.build({ units = units, findings = all, coverage = coverage, stale = stale, lua = LUA,
  checkCoverage = O.suites.journeys and not O.only,
  out = OUT, seconds = os.time() - t0, quick = O.quick, known = known, jobs = JOBS })
local f = io.open(OUT .. "/report.md", "w")
f:write(md); f:close()
print(summary)
print("report: " .. OUT .. "/report.md")
os.exit((summary:find("^PASS") and 0) or 1)
