-- Loads the journeys in tests/release/journeys/*.lua. A file returns one journey or a list of them:
--   {
--     name = "ledger-today",            -- default: the file name (a list needs a name on each)
--     title = "A Ledger player checks today's gold",
--     covers = { "agb-301-activity-toolbar" }, -- the changelog fragments (changes/<slug>.md) it tests
--     features = { "Activity" },        -- the docs/features.md sections it walks
--     boot = { pro = false, data = "generated", seed = 1, mode = "standalone", skin = "stone", size = "960x588",
--              text = "normal", combat = false, clock = { year = 2026, month = 12, day = 20 }, alts = 24,
--              tz = "Europe/Berlin" },
--              -- the starting point; every key optional (combat: log in in a fight; clock: the computer's date at
--              -- the login, or a list of them, one per phase; alts: the account holds that many characters; tz: the
--              -- computer's time zone, set as TZ for the journey's processes)
--     run = function(P) ... end,        -- the player's actions (engine/driver.lua), or:
--     phases = { function(P) ... end, function(P) ... end }, -- a /reload between phases (same saved data)
--   }
local Journeys = {}

function Journeys.files()
  local list = {}
  local p = io.popen('ls tests/release/journeys/*.lua 2>/dev/null')
  if p then
    for line in p:lines() do list[#list + 1] = line end
    p:close()
  end
  table.sort(list)
  return list
end

-- Every journey: { name, title, covers, features, boot, phases, file }. Errors loading a file come back as a
-- second list of { file, message }.
function Journeys.all()
  local out, errors, seen = {}, {}, {}
  for _, file in ipairs(Journeys.files()) do
    local ok, v = pcall(dofile, file)
    if not ok then
      errors[#errors + 1] = { file, tostring(v) }
    elseif type(v) ~= "table" then
      errors[#errors + 1] = { file, "returns " .. type(v) .. ", not a journey" }
    else
      local list = (v.run or v.phases) and { v } or v
      local base = file:match("([^/]+)%.lua$")
      for i, j in ipairs(list) do
        j.name = j.name or (#list == 1 and base or (base .. "-" .. i))
        j.file = file
        j.covers, j.features, j.boot = j.covers or {}, j.features or {}, j.boot or {}
        j.phases = j.phases or { j.run }
        if seen[j.name] then
          errors[#errors + 1] = { file, "journey name " .. j.name .. " is used twice" }
        elseif type(j.phases[1]) ~= "function" then
          errors[#errors + 1] = { file, "journey " .. j.name .. " has no run function" }
        else
          seen[j.name] = true
          out[#out + 1] = j
        end
      end
    end
  end
  return out, errors
end

function Journeys.get(name)
  local list = Journeys.all()
  for _, j in ipairs(list) do if j.name == name then return j end end
end

return Journeys
