-- Seeded random numbers that give the same sequence under Lua 5.1, LuaJIT and 5.4 (math.random does not):
-- Park-Miller minimal standard, every product below 2^53.
local Rng = {}
Rng.__index = Rng

function Rng.new(seed)
  local s = math.floor(tonumber(seed) or 1) % 2147483647
  if s <= 0 then s = s + 2147483646 end
  return setmetatable({ s = s }, Rng)
end

-- A float in [0, 1).
function Rng:float()
  self.s = (self.s * 16807) % 2147483647
  return (self.s - 1) / 2147483646
end

-- An integer in [a, b] (or [1, a]).
function Rng:int(a, b)
  if not b then a, b = 1, a end
  return a + math.floor(self:float() * (b - a + 1))
end

function Rng:pick(list)
  if #list == 0 then return nil end
  return list[self:int(#list)]
end

-- One key of a { key = weight } table, in a stable order.
function Rng:weighted(weights)
  local keys, total = {}, 0
  for k, w in pairs(weights) do if w > 0 then keys[#keys + 1] = k; total = total + w end end
  table.sort(keys)
  local x = self:float() * total
  for _, k in ipairs(keys) do
    x = x - weights[k]
    if x < 0 then return k end
  end
  return keys[#keys]
end

return Rng
