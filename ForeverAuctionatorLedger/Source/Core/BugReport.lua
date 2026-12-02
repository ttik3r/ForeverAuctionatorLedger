-- Bug report text for /ahl bug: plain text for a GitHub issue. BR.Build(db, env) is pure: it reads only db and env,
-- and nothing is sent anywhere. No names, realms, gold amounts or item names are included; error text is scrubbed
-- (file paths reduced to file:line, Name-Realm replaced with <char>).
local A = AHLedger
local BR = {}
A.BugReport = BR

BR.HEADER = "No names, realms or gold amounts are included. Review before posting."
BR.LINES = 20
local LISTS = { "sales", "purchases", "failures", "other", "crafts", "loot", "sessions" }

-- Keeps only file:line of any Lua file path, and hides Name-Realm pairs.
function BR.Scrub(text)
  text = tostring(text)
  text = text:gsub("[^%s]*[\\/]([%w_%-%.]+%.lua):(%d+)", "%1:%2")
  return (text:gsub("%a[%a']*%-%a[%w']*", "<char>"))
end

local function tail(list, n)
  local out = {}
  for i = math.max(1, #list - n + 1), #list do out[#out + 1] = list[i] end
  return out
end

-- env: version, build, locale, auctionator (true when loaded), auctionatorVersion, page; errors and log default to
-- A.ErrorLog and A.debugLog. The Skin and text size come from db.settings.
function BR.Build(db, env)
  env = env or {}
  local s = db.settings or {}
  local out = {}
  local function add(line) out[#out + 1] = line end

  add("AHLedger bug report")
  add(BR.HEADER)
  add("")
  add("Addon: " .. (env.version or "unknown"))
  add("Game: " .. (env.build or "unknown") .. ", locale " .. (env.locale or "unknown"))
  if env.auctionator then
    add("Auctionator: loaded, version " .. (env.auctionatorVersion or "unknown"))
  else
    add("Auctionator: not loaded")
  end
  add("Goblinomics: " .. (s.goblinomics and "on" or "off"))
  add("Skin: " .. (s.skin or "default") .. ", text size " .. (s.textSize or "normal") .. ", page " .. (env.page or "unknown"))
  add("")
  add("Schema version: " .. tostring(db.version))
  local counts = {}
  for _, k in ipairs(LISTS) do counts[#counts + 1] = k .. " " .. #(db[k] or {}) end
  add("Records: " .. table.concat(counts, ", "))
  add("")

  add("Debug log (last " .. BR.LINES .. "):")
  local log = tail(env.log or A.debugLog or {}, BR.LINES)
  if #log == 0 then add("  none") end
  for _, msg in ipairs(log) do add("  " .. BR.Scrub(msg)) end
  add("")

  add("Errors (last " .. BR.LINES .. "):")
  local errors = tail(env.errors or A.ErrorLog or {}, BR.LINES)
  if #errors == 0 then add("  none") end
  for _, e in ipairs(errors) do
    add("  " .. date("%Y-%m-%d %H:%M", e.t) .. " " .. tostring(e.event) .. ": " .. BR.Scrub(e.msg))
  end
  return table.concat(out, "\n")
end

-- Live values for the report; each lookup is pcall-wrapped so a missing API leaves "unknown".
function BR.Env()
  local function meta(name, key)
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, v = pcall(function() return get and get(name, key) end)
    return ok and type(v) == "string" and v ~= "" and v or nil
  end
  local env = { version = meta(A.name, "Version") }
  local ok, v, b = pcall(GetBuildInfo)
  if ok and v then env.build = tostring(v) .. " (" .. tostring(b) .. ")" end
  local okL, loc = pcall(GetLocale)
  if okL then env.locale = loc end
  local state, aver = A.Settings.AddonStatus("Auctionator")
  env.auctionator = state == "loaded"
  env.auctionatorVersion = aver
  return env
end
