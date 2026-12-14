-- Adapter for SkillUp Forever, through its public API (SkillUpForever.API, version 1; docs/api.md in cjber/skillup-forever).
-- SkillUp is GPL-3.0-or-later and its trainer data CMaNGOS's (GPL-3.0): this file only calls its API at run time, nothing
-- of its code or data is copied here. Every call runs under pcall and every answer is type-checked: a missing addon, a
-- version other than 1, a missing function, an error, a bad answer or "loading"/"none" all read as no answer, and the
-- caller keeps its own data. Its recipeID is the craft spell id, the key of our recipe cache and trainer rows.
--   SU.Requirement(spell) -> { skill, source = "trainer" or "item", fee (trainer fee in copper, trainer recipes only),
--     recipeItem }: the skill a recipe is learned at (the trainer's ask), or nil.
--   SU.Levels(spell) -> { orange, yellow, green, grey } as LevelUp.CleanThresholds returns them, or nil.
--   SU.Characters() -> { key }: the characters SkillUp saved, in its own key form; SU.Knows(key, spell) -> true or false:
--     whether it saved the spell as learned by that character (FAL-503).
-- Requirement and Levels are static data: kept until SkillUp says (Subscribe) that its saved variables finished loading;
-- a "loading" answer is never kept. SU.Version() moves then, so caches built from the answers know to drop them.
-- What a character learned changes while you play: Characters and Knows are kept until any Subscribe callback (the next read
-- asks again), and SU.Stamp() moves then.
local A = AHLedger
local SU = {}
A.SkillUp = SU

local requirements, levels = {}, {}
local version, pending, subscribedTo = 0, false, nil
local charsKept, knowsKept, dirty, epoch = nil, {}, false, 0

local function apiOf(root)
  local a = root.API
  if type(a) == "table" and a.version == 1 then return a end
end

-- The API table when SkillUp Forever is loaded with API version 1, else nil.
local function api()
  local root = SkillUpForever
  if type(root) ~= "table" then return nil end
  local ok, a = pcall(apiOf, root)
  return ok and a or nil
end

-- SkillUp answered "loading" to something: when its Subscribe next fires, the answers are real and ours are stale.
local function onChange()
  dirty = true
  if not pending then return end
  pending = false
  requirements, levels = {}, {}
  version = version + 1
  if A.Data and A.Data.Changed then A.Data.Changed() end
end

-- Once per API table: a failed Subscribe is not retried on every read.
local function subscribe(a)
  if subscribedTo == a then return end
  subscribedTo = a
  pcall(function() local f = a.Subscribe; if type(f) == "function" then f(onChange) end end)
end

local function invoke(a, name, ...)
  local f = a[name]
  if type(f) ~= "function" then return nil, "missing" end
  return f(...)
end

-- name(...) of the API: the first answer, or nil and why ("loading", "none", "missing", "error").
local function call(name, ...)
  local a = api()
  if not a then return nil, "missing" end
  subscribe(a)
  local ok, r, why = pcall(invoke, a, name, ...)
  if not ok then return nil, "error" end
  if r == nil and why == "loading" then pending = true end
  return r, why
end

local function num(v) return type(v) == "number" and v == v and v < math.huge and v or nil end

-- True when SkillUp Forever's API (version 1) is there; it may still be loading.
function SU.Available() return api() ~= nil end

-- Moves when SkillUp's answers changed under us (it finished loading): the stamp of caches built from them.
function SU.Version() return version end

-- The learn requirement of a recipe spell: { skill (whole, 1 or more), source ("trainer" or "item"), fee (copper, above 0,
-- a trainer's price only), recipeItem }, or nil (no SkillUp, loading, unknown recipe, a bad answer).
function SU.Requirement(spell)
  if type(spell) ~= "number" then return nil end
  local hit = requirements[spell]
  if hit ~= nil then return hit or nil end
  local r, why = call("RecipeRequirement", spell)
  if r == nil and why == "loading" then return nil end
  local out = false
  local skill = type(r) == "table" and num(r.skill)
  if skill and skill >= 1 and (r.source == "trainer" or r.source == "item") then
    local fee = r.source == "trainer" and num(r.trainerFee)
    out = { skill = math.floor(skill), source = r.source, fee = fee and fee > 0 and math.floor(fee) or nil,
      recipeItem = r.source == "item" and num(r.recipeItem) or nil }
  end
  if r ~= nil or why == "none" then requirements[spell] = out end
  return out or nil
end

-- The skill-up thresholds of a recipe spell: { orange (the skill it is learned at, when it has one), yellow, green, grey }
-- cleaned by LevelUp.CleanThresholds (yellow below grey), or nil.
function SU.Levels(spell)
  if type(spell) ~= "number" then return nil end
  local hit = levels[spell]
  if hit ~= nil then return hit or nil end
  local r, why = call("RecipeSkill", spell)
  if r == nil and why == "loading" then return nil end
  local out = false
  if type(r) == "table" then
    out = A.LevelUp.CleanThresholds({ orange = num(r.orange), yellow = num(r.yellow), green = num(r.green), grey = num(r.grey) }) or false
  end
  if r ~= nil or why == "none" then levels[spell] = out end
  return out or nil
end

local function stale() -- a callback came: what a character learned is asked again
  if dirty then
    charsKept, knowsKept, dirty = nil, {}, false
    epoch = epoch + 1
  end
end

-- Moves when what SkillUp says about learned recipes may have changed: the stamp of caches built from SU.Characters/Knows.
function SU.Stamp() stale(); return epoch end

-- The characters SkillUp saved (strings, its key form), or nil (no SkillUp, loading, a bad answer).
function SU.Characters()
  stale()
  if charsKept then return charsKept end
  local r, why = call("Characters")
  if r == nil and why == "loading" then return nil end
  local out = {}
  if type(r) == "table" then
    for _, k in ipairs(r) do if type(k) == "string" and k ~= "" then out[#out + 1] = k end end
  end
  if why ~= "missing" then charsKept = out end
  return out
end

-- true when SkillUp saved the spell as learned by that character (a key from SU.Characters); false when it did not, does not
-- know the spell or the key, or answered something else; nil while it is loading (asked again).
function SU.Knows(key, spell)
  if type(key) ~= "string" or type(spell) ~= "number" then return nil end
  stale()
  local own = knowsKept[key]
  if own and own[spell] ~= nil then return own[spell] end
  local r, why = call("Knows", key, spell)
  if r == nil and why == "loading" then return nil end
  if not own then own = {}; knowsKept[key] = own end
  own[spell] = r == true
  return own[spell]
end

-- Forget what is kept (tests; and a profile change would call it).
function SU.Reset()
  requirements, levels, pending = {}, {}, false
  charsKept, knowsKept, dirty = nil, {}, false
  version, epoch = version + 1, epoch + 1
end

A.Events.Register("PLAYER_LOGIN", function()
  local a = api()
  if a then subscribe(a) end
end)
