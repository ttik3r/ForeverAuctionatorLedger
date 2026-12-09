-- The agent skills in skills/ and the plugins that carry them (FAL-263). Plain file scans, no addon load.
-- Run from the repo root. Claude Code finds every skill under the plugin's skills path on its own; Codex takes a
-- list (skills/.codex-plugin/plugin.json), so a new skill has to be added there.
local failed, total = 0, 0
local function check(ok, msg) total = total + 1; if not ok then failed = failed + 1; print("FAIL " .. msg) end end
local function read(path)
  local f = assert(io.open(path)); local s = f:read("*a"); f:close(); return s
end

local skills = {}
for dir in io.popen("ls -d skills/*/"):lines() do
  local name = dir:match("^skills/([^/]+)/$")
  local front = "\n" .. (read(dir .. "SKILL.md"):match("^%-%-%-\n(.-)\n%-%-%-\n") or "")
  check(front:match("\nname: ([^\n]+)") == name, name .. ": front matter name is the folder name")
  check(front:find("\ndescription: %S") ~= nil, name .. ": front matter has a description")
  skills[#skills + 1] = name
end
table.sort(skills)
check(#skills >= 3, "skills found")

local claude = read(".claude-plugin/marketplace.json")
check(claude:find('"source": "./skills"', 1, true) and claude:find('"skills": ["./"]', 1, true),
  "Claude Code plugin carries all of skills/")
check(read(".agents/plugins/marketplace.json"):find('"path": "./skills"', 1, true), "Codex marketplace points at skills/")

local listed = {}
for name in read("skills/.codex-plugin/plugin.json"):gmatch('"%./([%w%-]+)"') do listed[#listed + 1] = name end
table.sort(listed)
check(table.concat(listed, " ") == table.concat(skills, " "),
  "Codex plugin lists every skill: has " .. table.concat(listed, " ") .. ", want " .. table.concat(skills, " "))

for _, file in ipairs({ ".claude-plugin/marketplace.json", ".agents/plugins/marketplace.json", "skills/.codex-plugin/plugin.json" }) do
  check(read(file):find('"name": "fal"', 1, true), file .. ": plugin named fal")
end

print(string.format("%d checks, %d failed", total, failed))
os.exit(failed == 0 and 0 or 1)
