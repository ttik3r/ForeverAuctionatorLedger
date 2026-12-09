-- Translations (FAL-223): every L["..."] key in Source/ has a translation in each Source/Locales file, no locale
-- keeps a key the source no longer uses, and each translation keeps its key's format specifiers (in order) and
-- its color, texture and link codes, so string.format and the client's escapes work the same in every language.
-- Plain file scans, no addon load. Run from the repo root; a failure lists the keys to add or remove.
local failed, total = 0, 0
local function check(ok, msg) total = total + 1; if not ok then failed = failed + 1; print("FAIL " .. msg) end end
local function read(path)
  local f = assert(io.open(path, "rb")); local s = f:read("*a"); f:close(); return s
end
local load = loadstring or load

-- The keys of one source file: each L["..."] or A.L["..."] literal, decoded. A key built from more than one
-- literal, or a lookup by a variable, cannot be found by this scan, so it fails.
local function scanKeys(file, src, keys)
  local pos = 1
  while true do
    local s, q = src:find('L%["', pos)
    if not s then break end
    if s > 1 and src:sub(s - 1, s - 1):match("[%w_]") then
      pos = q + 1
    else
      local i = q + 1
      while true do
        local c = src:sub(i, i)
        if c == "\\" then i = i + 2
        elseif c == '"' or c == "" or c == "\n" then break
        else i = i + 1 end
      end
      check(src:sub(i, i + 1) == '"]', file .. ": an L[...] key is one plain literal: " .. src:sub(s, i + 1))
      local fn = load("return " .. src:sub(q, i))
      local key = fn and fn()
      if type(key) == "string" then keys[key] = keys[key] or file end
      pos = i + 1
    end
  end
  local localL = src:find("\nlocal L = A%.L\n") ~= nil
  for dyn in src:gmatch("%f[%w_]A%.L%[[^\"]") do check(false, file .. ": A.L is indexed by a literal only: " .. dyn) end
  if localL then
    for dyn in src:gmatch("%f[%w_%.]L%[[^\"]") do check(false, file .. ": L is indexed by a literal only: " .. dyn) end
  end
end

-- The codes a translation must keep: format specifiers in order, and the sorted escapes (a colored word may move).
local function codes(s)
  local specs, esc = {}, {}
  for spec in s:gmatch("%%[-+#0]*%d*%.?%d*[cdiouxXeEfgGqs%%]") do specs[#specs + 1] = spec end
  for e in s:gmatch("|c%x%x%x%x%x%x%x%x") do esc[#esc + 1] = e end
  for e in s:gmatch("|T[^|]*|t") do esc[#esc + 1] = e end
  for e in s:gmatch("|H[^|]*|h") do esc[#esc + 1] = e end
  for e in s:gmatch("|[rn]") do esc[#esc + 1] = e end
  table.sort(esc)
  return table.concat(specs, " "), table.concat(esc, " ")
end

local keys = {}
local p = io.popen("find ForeverAuctionatorLedger/Source -name '*.lua' ! -path '*/Source/Locales/*' | sort")
for file in p:lines() do scanKeys(file, read(file), keys) end
p:close()
local nkeys = 0
for _ in pairs(keys) do nkeys = nkeys + 1 end
check(nkeys > 0, "the source has L[...] keys")

-- Locale files, in toc order; each calls AHLedger.AddLocale once.
local listed = {}
for line in io.lines("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc") do
  local f = line:match("^(Source/Locales/[^/]+%.lua)%s*$")
  if f then listed[#listed + 1] = f end
end
local inToc = {}
for _, f in ipairs(listed) do inToc[f] = true end
for f in io.popen("cd ForeverAuctionatorLedger && ls Source/Locales/*.lua"):lines() do
  check(inToc[f], f .. " is listed in the toc")
end
check(#listed >= 4, "the toc lists the locale files")

local savedA = AHLedger
for _, f in ipairs(listed) do
  local calls, tr, dup = 0, {}, {}
  AHLedger = { AddLocale = function(codesFor, fill)
    calls = calls + 1
    check(type(codesFor) == "table" and #codesFor > 0, f .. " names its client locales")
    fill(setmetatable({}, { __newindex = function(_, k, v)
      if tr[k] ~= nil then dup[#dup + 1] = k end
      tr[k] = v
    end }))
  end }
  dofile("ForeverAuctionatorLedger/" .. f)
  check(calls == 1, f .. " calls AddLocale once")
  check(#dup == 0, f .. " sets each key once: " .. table.concat(dup, " | "))
  local missing, stale = {}, {}
  for k in pairs(keys) do if tr[k] == nil then missing[#missing + 1] = k end end
  for k, v in pairs(tr) do
    if keys[k] == nil then stale[#stale + 1] = k
    else
      check(type(v) == "string" and v ~= "", f .. ": a translation is text: " .. k)
      if type(v) == "string" then
        local ks, ke = codes(k)
        local vs, ve = codes(v)
        check(ks == vs, f .. ": the format specifiers (" .. ks .. ") stay, in order: " .. k)
        check(ke == ve, f .. ": the color, texture and link codes stay: " .. k)
      end
    end
  end
  table.sort(missing); table.sort(stale)
  check(#missing == 0, f .. " translates every key; missing " .. #missing .. ":\n  " .. table.concat(missing, "\n  "))
  check(#stale == 0, f .. " has no key the source no longer uses; stale " .. #stale .. ":\n  " .. table.concat(stale, "\n  "))
end
AHLedger = savedA

print(string.format("%d checks, %d failed (%d keys)", total, failed, nkeys))
os.exit(failed == 0 and 0 or 1)
