-- What the journeys test against what this release changes: every changelog fragment a player notices
-- (changes/*.md outside the contributors group) needs a journey that names it in `covers`, and every section of
-- docs/features.md a journey that names it in `features`.
local Coverage = {}

local function read(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

-- { slug, section, subject, text } for each fragment, sorted by slug.
function Coverage.fragments()
  local list = {}
  local p = io.popen("ls changes/*.md 2>/dev/null")
  for path in p:lines() do
    local slug = path:match("([^/]+)%.md$")
    if slug ~= "README" then
      local s = read(path) or ""
      local section = s:match("^%-%-%-%s*\n.-section:%s*(%S+)") or "?"
      local body = s:gsub("^%-%-%-.-\n%-%-%-%s*\n", "")
      local subject = body:match("%*%*(.-)%*%*") or body:match("%S[^\n]*") or ""
      list[#list + 1] = { slug = slug, section = section, subject = subject, text = body }
    end
  end
  p:close()
  table.sort(list, function(a, b) return a.slug < b.slug end)
  return list
end

function Coverage.features()
  local list = {}
  for line in (read("docs/features.md") or ""):gmatch("[^\n]+") do
    local h = line:match("^## (.-)%s*$")
    if h then list[#list + 1] = h end
  end
  return list
end

-- journeys: { { name, covers = {...}, features = {...} } }. Returns a report table:
--   { fragments, uncovered = {fragment}, byFragment = { slug = {journey names} }, features, missingFeatures = {heading},
--     unknownFeatures = { {journey, name} }, staleCovers = { {journey, slug} } }
function Coverage.check(journeys)
  local r = { fragments = Coverage.fragments(), features = Coverage.features(), uncovered = {}, byFragment = {},
    missingFeatures = {}, unknownFeatures = {}, staleCovers = {}, byFeature = {}, errors = {} }
  if #r.features == 0 then r.errors[#r.errors + 1] = "docs/features.md is missing or has no \"## \" sections" end
  if #journeys == 0 then r.errors[#r.errors + 1] = "there are no journeys" end
  local slugs, heads = {}, {}
  for _, f in ipairs(r.fragments) do slugs[f.slug] = f end
  for _, h in ipairs(r.features) do heads[h] = true end
  for _, j in ipairs(journeys) do
    for _, slug in ipairs(j.covers or {}) do
      if slugs[slug] then
        r.byFragment[slug] = r.byFragment[slug] or {}
        table.insert(r.byFragment[slug], j.name)
      else
        r.staleCovers[#r.staleCovers + 1] = { j.name, slug } -- released already (the fragment is gone): fine
      end
    end
    for _, h in ipairs(j.features or {}) do
      if heads[h] then
        r.byFeature[h] = r.byFeature[h] or {}
        table.insert(r.byFeature[h], j.name)
      else
        r.unknownFeatures[#r.unknownFeatures + 1] = { j.name, h }
      end
    end
  end
  for _, f in ipairs(r.fragments) do
    if f.section ~= "contributors" and not r.byFragment[f.slug] then r.uncovered[#r.uncovered + 1] = f end
  end
  for _, h in ipairs(r.features) do
    if not r.byFeature[h] then r.missingFeatures[#r.missingFeatures + 1] = h end
  end
  return r
end

function Coverage.ok(r) return #r.errors == 0 and #r.uncovered == 0 and #r.missingFeatures == 0 and #r.unknownFeatures == 0 end

return Coverage
