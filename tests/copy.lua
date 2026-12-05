-- Player-facing copy (AHL-180): the Plan page is never called "Home", and finished work is not named after
-- features that were renamed or cut. Plain file scans, no addon load. Run from the repo root.
local failed, total = 0, 0
local function check(ok, msg) total = total + 1; if not ok then failed = failed + 1; print("FAIL " .. msg) end end
local function read(path)
  local f = assert(io.open(path)); local s = f:read("*a"); f:close(); return s
end
local function list(cmd)
  local out = {}
  for l in io.popen(cmd):lines() do out[#out + 1] = l end
  return out
end

-- "Home" as a word names a page that no longer exists; "Home faction AH" is the faction auction house.
local function homeHits(text)
  local n = 0
  for word, rest in text:gmatch("%f[%w]([Hh]ome)%f[%W](.-)\n") do
    if word == "Home" and not rest:find("^ faction") then n = n + 1 end
  end
  return n
end

for _, file in ipairs(list("find ForeverAuctionatorLedger -name '*.lua' -o -name '*.xml'")) do
  local src = read(file)
  -- string literals only: comments may still describe history
  for lit in src:gmatch('"([^"\n]*)"') do
    check(homeHits(lit .. "\n") == 0, file .. ': a string names the Plan page "Home": ' .. lit)
  end
  -- "Goldmaking" is the tools page's own label (LedgerView); no other string uses it
  if not file:find("LedgerView.lua", 1, true) then
    for lit in src:gmatch('"([^"\n]*)"') do
      check(not lit:find("Goldmaking", 1, true), file .. ': a string says "Goldmaking": ' .. lit)
    end
  end
end

local docs = { "README.md", "PRODUCT.md", "docs/design.md", "docs/plan-modes.md", "docs/research-next.md" }
for _, file in ipairs(docs) do
  local src = read(file)
  check(homeHits(src) == 0, file .. ' still names a "Home" page')
  check(not src:lower():find("restock", 1, true), file .. " still mentions Restock")
  check(not src:find("Items per day", 1, true), file .. " still mentions Items per day")
end
for _, file in ipairs(list("ls changes/*.md")) do
  check(not read(file):lower():find("restock", 1, true), file .. " still mentions Restock")
end
check(not read("README.md"):find("Phase 1", 1, true), "README still says Phase 1")

print(string.format("%d checks, %d failed", total, failed))
os.exit(failed == 0 and 0 or 1)
