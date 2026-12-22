-- FAL-653: Before & after counts your local calendar days in every time zone. CI runs in UTC, where a local day and a
-- Market day are the same day, so this file runs its checks once per zone below, each in its own process (the C
-- library reads TZ from the environment). Run from the repo root: lua5.1 tests/phases_tz.lua
local ZONES = { -- the zone and its UTC offset on 2027-01-15, which proves the zone is installed
  { "UTC", "+0000" }, { "Europe/Berlin", "+0100" }, { "America/Los_Angeles", "-0800" }, { "Australia/Sydney", "+1100" },
  { "Pacific/Kiritimati", "+1400" }, { "Etc/GMT+12", "-1200" } }

local zone = os.getenv("FAL_TZ_CHILD")
if not zone then
  local interp, failed = arg and arg[-1] or "lua5.1", {}
  for _, z in ipairs(ZONES) do
    local rc = os.execute(string.format("FAL_TZ_CHILD='%s' TZ='%s' %s tests/phases_tz.lua", z[1], z[1], interp))
    if rc ~= 0 and rc ~= true then failed[#failed + 1] = z[1] end
  end
  if #failed > 0 then print("FAIL in " .. table.concat(failed, ", ")); os.exit(1) end
  print("all " .. #ZONES .. " zones passed")
  return
end

function time(t) if t then return os.time(t) end return os.time() end
date = os.date
for _, f in ipairs({ "Core/Init", "Core/Locale", "Core/Util", "Ledger/Market", "Ledger/Phases" }) do
  dofile("ForeverAuctionatorLedger/Source/" .. f .. ".lua")
end
local P, M = FAL.Phases, FAL.Market
local fails, count = 0, 0
local function eq(got, want, label)
  count = count + 1
  if got ~= want then
    fails = fails + 1
    print("FAIL " .. zone .. ": " .. label .. ": got " .. tostring(got) .. " want " .. tostring(want))
  end
end

local offset
for _, z in ipairs(ZONES) do if z[1] == zone then offset = z[2] end end
eq(os.date("%z", P.Midnight(2027, 1, 15)), offset, "the zone's offset on 2027-01-15")

-- Auctionator's day 0 is a local midnight (its SCAN_DAY_0); without Auctionator the Market counts from a UTC midnight.
local DAY0S = { { "local", P.Midnight(2020, 1, 1) }, { "UTC", M.FALLBACK_DAY0 } }
local function at(y, m, d, h, mi) return os.time({ year = y, month = m, day = d, hour = h, min = mi }) end
-- EU, US and Australian summer time change days and the days after, a winter and a summer day
for _, c in ipairs({ { 2027, 1, 15 }, { 2027, 3, 14 }, { 2027, 3, 15 }, { 2027, 3, 28 }, { 2027, 3, 29 }, { 2027, 4, 4 },
  { 2027, 4, 5 }, { 2027, 7, 1 }, { 2027, 10, 3 }, { 2027, 10, 4 }, { 2027, 10, 31 }, { 2027, 11, 1 }, { 2027, 11, 7 },
  { 2027, 11, 8 } }) do
  local y, mo, d = c[1], c[2], c[3]
  local on = string.format("%04d-%02d-%02d", y, mo, d)
  for _, hm in ipairs({ { 0, 30 }, { 11, 50 }, { 23, 30 } }) do
    local now, when = at(y, mo, d, hm[1], hm[2]), string.format(" (%s %02d:%02d)", on, hm[1], hm[2])
    eq(P.DaysIn({ t = P.Midnight(y, mo, d - 2), at = P.Midnight(y, mo, d - 2) + 15 * 3600 }, now), 2,
      "an evening marker two days ago: its after side from the next day, two days" .. when)
    eq(P.DaysIn({ t = P.Midnight(y, mo, d) }, now), 1, "a marker today: day 1" .. when)
    eq(P.DaysIn({ t = P.Midnight(y, mo, d - 2) }, now), 3, "two days ago: three days" .. when)
    eq(P.Window({ t = P.Midnight(y, mo, d + 3) }, now).startsIn, 3, "in 3 days: starts in 3" .. when)
    eq(P.Window({ t = P.Midnight(y, mo, d + 1) }, now).startsIn, 1, "tomorrow: starts in 1" .. when)
  end
  local mid, nextMid = P.Midnight(y, mo, d), P.Midnight(y, mo, d + 1)
  eq(P.MarketDay(mid, DAY0S[1][2]), math.floor((mid - DAY0S[1][2]) / 86400 + 0.5),
    "with a local day 0 the Market day of " .. on .. " is its calendar day")
  for _, z0 in ipairs(DAY0S) do
    local md = P.MarketDay(mid, z0[2])
    eq(P.MarketDay(nextMid, z0[2]) - md, 1, "the day after " .. on .. " is the next Market day (" .. z0[1] .. " day 0)")
    local from = M.DayStart(md, z0[2])
    local overlap = math.min(from + 86400, nextMid) - math.max(from, mid)
    eq(overlap * 2 >= nextMid - mid, true, "the Market day of " .. on .. " holds most of it (" .. z0[1] .. " day 0)")
  end
end

print(zone .. ": " .. count .. " checks, " .. fails .. " failed")
os.exit(fails == 0 and 0 or 1)
