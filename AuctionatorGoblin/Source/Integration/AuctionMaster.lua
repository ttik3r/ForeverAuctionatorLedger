-- Adapter for AuctionMaster (AGB-326), through its public read-only API (AuctionMaster.API, API.md in its release): the one
-- file that names the AuctionMaster global. AuctionMaster is All Rights Reserved: this file calls its API at run time only,
-- nothing of its code is copied. The API is looked up at each call, so it does not matter when AuctionMaster set it up; each
-- function is type-checked before the call and every call runs under pcall. An answer that is not a positive number (zero
-- or more for an age), or is a secret value, counts as none: without AuctionMaster, or with one this code was not written
-- for, nothing here changes what the addon does.
--   AM.Loaded() -> true while AuctionMaster.API has a usual price function.
--   AM.Prices(item) -> usual, lowest, age: its usual price (GetUsualPrice from 11.10.0, else GetMarketPrice, the same function
--     under its old name; the median of the lowest price over about 30 days), the lowest price in its latest data (copper per
--     unit), and how old that data is (seconds; GetDataAge, which applies to the lowest price only). Each nil when unknown.
--     item: an item id or link; gear is priced per item level, so a link.
local A = AGB
local AM = {}
A.AuctionMaster = AM

local function apiOf() return AuctionMaster.API end -- raises inside pcall when AuctionMaster is missing
local function fieldOf(api, name) return api[name] end

-- AuctionMaster.API's function `name`, or nil.
local function fn(name)
  local ok, api = pcall(apiOf)
  if not (ok and type(api) == "table") then return nil end
  local okF, f = pcall(fieldOf, api, name)
  return okF and type(f) == "function" and f or nil
end

local function usualFn() return fn("GetUsualPrice") or fn("GetMarketPrice") end

local function readable(v) return not (issecretvalue and issecretvalue(v)) end

-- f(item) when it answers a readable number of at least `min`, else nil.
local function ask(f, item, min)
  if not f then return nil end
  local ok, v = pcall(f, item)
  if ok and readable(v) and type(v) == "number" and v >= min then return v end
  return nil
end

function AM.Loaded() return usualFn() ~= nil end

function AM.Prices(item)
  local usual = ask(usualFn(), item, 1)
  local lowest = ask(fn("GetLowestPrice"), item, 1)
  return usual, lowest, lowest and ask(fn("GetDataAge"), item, 0) or nil
end
