-- The agent skills in skills/ and the plugin that carries agb-api (AGB-263). Plain file scans, no addon load, and
-- no JSON parser: the manifests are checked by the lines they must hold. Run from the repo root.
local failed, total = 0, 0
local function check(ok, msg) total = total + 1; if not ok then failed = failed + 1; print("FAIL " .. msg) end end
local function read(path)
  local f = assert(io.open(path)); local s = f:read("*a"); f:close(); return s
end
local function has(text, s) return text:find(s, 1, true) ~= nil end

-- every skill: front matter whose name is the folder, and a description
local count = 0
for dir in io.popen("ls -d skills/*/"):lines() do
  local name = dir:match("^skills/([^/]+)/$")
  local front = "\n" .. (read(dir .. "SKILL.md"):match("^%-%-%-\n(.-)\n%-%-%-\n") or "")
  check(front:match("\nname: ([^\n]+)") == name, name .. ": front matter name is the folder name")
  check(front:find("\ndescription: %S") ~= nil, name .. ": front matter has a description")
  count = count + 1
end
check(count >= 3, "skills found")

-- the plugin is agb-api alone: an addon author installs it in their own repository, where agb-contributing and
-- agb-triage (which need a clone) must not fire
local claude = read(".claude-plugin/marketplace.json")
check(has(claude, '"name": "agb",') and has(claude, '"owner": {'), "Claude marketplace agb with an owner")
check(has(claude, '"name": "agb-api",') and has(claude, '"source": "./skills",'), "Claude plugin agb-api from skills/")
check(claude:match('"skills": %[%s*"%./agb%-api"%s*%]') ~= nil, "Claude plugin carries agb-api only")
local market = read(".agents/plugins/marketplace.json")
check(has(market, '"name": "agb",') and has(market, '"name": "agb-api",'), "Codex marketplace agb with plugin agb-api")
check(has(market, '"path": "./skills"'), "Codex plugin source is skills/")
local codex = read("skills/.codex-plugin/plugin.json")
check(has(codex, '"name": "agb-api",') and has(codex, '"description": '), "Codex plugin agb-api with a description")
check(codex:match('"skills": %[%s*"%./agb%-api"%s*%]') ~= nil, "Codex plugin carries agb-api only")
check(io.open("skills/agb-api/SKILL.md") ~= nil, "the plugin's skill exists")

print(string.format("%d checks, %d failed", total, failed))
os.exit(failed == 0 and 0 or 1)
