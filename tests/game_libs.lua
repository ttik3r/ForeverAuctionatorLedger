-- The game has no os, io or debug library (FAL-389): an add-on file may use one only behind a guard on the same line,
-- "(os and os.time) or time", as the tests run in plain Lua where they exist and would never fail on it.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq)
  -- One line of code, its strings and comment removed: the unguarded library uses in it, as "os.date" ...
  local function unguarded(line)
    line = line:gsub('\\.', ""):gsub('"[^"]*"', '""'):gsub("'[^']*'", "''"):gsub("%-%-.*$", "")
    local out = {}
    for lib, fn in line:gmatch("%f[%w_%.](%a+)%.([%a_]+)") do
      if (lib == "os" or lib == "io" or lib == "debug")
        and not line:find("(" .. lib .. " and " .. lib .. "." .. fn .. ")", 1, true) then
        out[#out + 1] = lib .. "." .. fn
      end
    end
    return out
  end
  eq(#unguarded('local day = os.date("%Y", now)'), 1, "an unguarded os.date is found")
  eq(#unguarded("return ((os and os.time) or time)(d)"), 0, "a guarded os.time passes")
  eq(#unguarded('print("os.date") -- os.time'), 0, "strings and comments do not count")

  local bad = {}
  local p = assert(io.popen("find ForeverAuctionatorLedger -name '*.lua'"))
  for file in p:lines() do
    local n = 0
    for line in io.lines(file) do
      n = n + 1
      for _, use in ipairs(unguarded(line)) do bad[#bad + 1] = file .. ":" .. n .. " " .. use end
    end
  end
  p:close()
  eq(table.concat(bad, ", "), "", "add-on code uses os, io or debug without a guard (the game has none)")
end
