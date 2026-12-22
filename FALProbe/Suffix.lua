-- Random-suffix search (FAL-522): the Sniper and Mass buy search gear by the bare item key,
-- C_AuctionHouse.MakeItemKey(itemID), with the price sort and separateOwnerItems false. Does that list every suffix
-- ("of the Bear") and item level of a random-suffix item, or only the base item?
-- /ahlprobe suffix <itemID or shift-clicked link>, with the AH open:
--   1. a browse search by the item's base name lists the versions on the AH (one itemKey per suffix and level);
--   2. the bare-key search, sent as the Sniper sends it, and every ITEM_SEARCH_RESULTS_UPDATED / _ADDED it brings,
--      each read by the key the event names (as the Sniper reads it), the rows' versions from their itemKey (or the
--      suffix field of their link when the key has none);
--   3. the verdict: "all" (every browsed version came back), "some", "none", "none-listed" (nothing on the AH),
--      "browse-empty" (the browse found nothing but the search did), "closed" (the AH closed first).
-- Saved to FAL_PROBE.suffix (newest 20 runs). It sends two AH queries per run and buys nothing.
local _, ns = ...
local db = ns.db

local RUNS_CAP, ROWS_CAP, PAGES = 20, 60, 5
local QUIET, TIMEOUT = 2, 10

local run -- the run in progress
local function after(s, fn) if C_Timer and C_Timer.After then C_Timer.After(s, fn) end end
local function api(name, ...)
  local AH = C_AuctionHouse
  local f = AH and AH[name]
  if type(f) ~= "function" then return false end
  local r = { pcall(f, ...) }
  if not r[1] then return false end
  return true, r[2], r[3]
end
local function sorts()
  local E = type(Enum) == "table" and Enum.AuctionHouseSortOrder
  if E and E.Price then return { { sortOrder = E.Price, reverseSort = false } } end
  return {}
end
local function plainKey(k)
  if type(k) ~= "table" then return nil end
  return { itemID = k.itemID, itemLevel = k.itemLevel, itemSuffix = k.itemSuffix, battlePetSpeciesID = k.battlePetSpeciesID }
end
local function keyString(k) return tostring(k.itemSuffix or 0) .. ":" .. tostring(k.itemLevel or 0) end
-- The suffix field of an item link (item:id:enchant:gem1:gem2:gem3:gem4:suffix:...), nil when it has none.
local function linkSuffix(link)
  local s = type(link) == "string" and link:match("item:%-?%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")
  return s and s ~= "0" and s or nil
end
local function ahOpen()
  local ah = _G.AuctionHouseFrame
  if not (ah and ah.IsVisible) then return false end
  local ok, v = pcall(ah.IsVisible, ah)
  return ok and v and true or false
end
-- fn once the AH's query throttle is ready (or after 5 s of waiting, when it never says so)
local function whenReady(r, fn, tries)
  tries = tries or 0
  local ok, ready = api("IsThrottledMessageSystemReady")
  if not ok or ready or tries >= 20 then return fn() end
  after(0.25, function() if run == r and r.step ~= "done" then whenReady(r, fn, tries + 1) end end)
end

local function sortedKeys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

local function finish(r, verdict)
  if r.step == "done" then return end
  r.step = "done"
  local found = {}
  for _, k in pairs(r.bare.byKey) do
    for v in pairs(k.versions) do found[v] = true end
  end
  local listed = r.browse.versions
  r.missing, r.extra = {}, {}
  for _, v in ipairs(sortedKeys(listed)) do if not found[v] then r.missing[#r.missing + 1] = v end end
  for _, v in ipairs(sortedKeys(found)) do if not listed[v] then r.extra[#r.extra + 1] = v end end
  r.found = sortedKeys(found)
  local nListed, nFound = #sortedKeys(listed), #r.found
  if verdict then r.verdict = verdict
  elseif nListed == 0 and nFound == 0 then r.verdict = "none-listed"
  elseif nListed == 0 then r.verdict = "browse-empty"
  elseif #r.missing == 0 then r.verdict = "all"
  elseif nFound == 0 then r.verdict = "none"
  else r.verdict = "some" end
  print("AHLP suffix " .. r.itemID .. " (" .. tostring(r.name) .. "): the AH lists " .. nListed .. " version(s), the bare-key search returned "
    .. nFound .. " (" .. r.bare.rowCount .. " rows): " .. r.verdict
    .. (#r.missing > 0 and (", missing suffix " .. table.concat(r.missing, ", ")) or ""))
end

-- ## Step 2: the bare-key search
local function readKey(r, key)
  local ok, n = api("GetNumItemSearchResults", key)
  local ks = keyString(key)
  local entry = { key = plainKey(key), n = ok and n or nil, versions = {}, full = select(2, api("HasFullItemSearchResults", key)) }
  r.bare.byKey[ks] = entry
  local rows, count = r.bare.rows, 0
  for i = 1, (ok and type(n) == "number") and n or 0 do
    local okr, row = api("GetItemSearchResultInfo", key, i)
    if okr and type(row) == "table" then
      count = count + 1
      local rk = type(row.itemKey) == "table" and row.itemKey or {}
      local ls = linkSuffix(row.itemLink)
      local v = (rk.itemSuffix and rk.itemSuffix ~= 0) and tostring(rk.itemSuffix) or ls or "0"
      entry.versions[v] = (entry.versions[v] or 0) + (row.quantity or 1)
      if #rows < ROWS_CAP then
        rows[#rows + 1] = { suffix = rk.itemSuffix, level = rk.itemLevel, linkSuffix = ls, qty = row.quantity,
          buyout = row.buyoutAmount, readBy = ks }
      end
    end
  end
  r.bare.rowCount = 0
  for _, k in pairs(r.bare.byKey) do r.bare.rowCount = r.bare.rowCount + (k.n or 0) end
  if entry.full == false and (r.bare.pages[ks] or 0) < PAGES then
    r.bare.pages[ks] = (r.bare.pages[ks] or 0) + 1
    api("RequestMoreItemSearchResults", key)
  end
  return count
end

local function bareStep(r)
  r.step = "bare"
  local ok, key = api("MakeItemKey", r.itemID)
  if not (ok and type(key) == "table") then return finish(r, "no-MakeItemKey") end
  r.bare.key = plainKey(key)
  whenReady(r, function()
    r.bare.sentAt = GetTime and GetTime() or time()
    if not api("SendSearchQuery", key, sorts(), false) then return finish(r, "no-SendSearchQuery") end
    after(TIMEOUT, function() if run == r and r.step == "bare" then r.bare.timeout = true; finish(r) end end)
  end)
end

local function onSearchResults(r, e, a1)
  local id = type(a1) == "table" and a1.itemID or a1
  if id ~= r.itemID then return end
  local ev = r.bare.events
  if #ev < 30 then
    ev[#ev + 1] = { event = e, key = type(a1) == "table" and plainKey(a1) or a1,
      after = r.bare.sentAt and GetTime and math.floor((GetTime() - r.bare.sentAt) * 100 + 0.5) / 100 or nil }
  end
  if type(a1) == "table" then readKey(r, a1) end
  if r.bare.key and (type(a1) ~= "table" or keyString(a1) ~= keyString(r.bare.key)) then
    -- also what the bare key itself reads now
    local ok, n = api("GetNumItemSearchResults", r.bare.key)
    r.bare.bareKeyRows = ok and n or nil
  end
  r.mark = (r.mark or 0) + 1
  local mark = r.mark
  after(QUIET, function() if run == r and r.mark == mark then finish(r) end end)
end

-- ## Step 1: browse by name
local function readBrowse(r)
  local ok, list = api("GetBrowseResults")
  if not (ok and type(list) == "table") then return end
  local versions = {}
  for _, b in ipairs(list) do
    local k = type(b) == "table" and b.itemKey
    if type(k) == "table" and k.itemID == r.itemID then
      local v = tostring(k.itemSuffix or 0)
      local o = versions[v] or { suffix = k.itemSuffix, levels = {}, qty = 0 }
      o.levels[#o.levels + 1] = k.itemLevel
      o.qty = o.qty + (b.totalQuantity or 0)
      o.minPrice = o.minPrice and b.minPrice and math.min(o.minPrice, b.minPrice) or o.minPrice or b.minPrice
      versions[v] = o
    end
  end
  r.browse.versions = versions
  r.browse.results = #list
  local okf, full = api("HasFullBrowseResults")
  if okf and full == false and r.browse.pages < PAGES then
    r.browse.pages = r.browse.pages + 1
    api("RequestMoreBrowseResults")
    return
  end
  bareStep(r)
end

local function start(itemID)
  local name = GetItemInfo and GetItemInfo(itemID)
  if not name and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(itemID) end
  if not name then
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    print("AHLP: item " .. itemID .. " is not loaded yet; run the command again in a second")
    return
  end
  local p = db()
  p.suffix = p.suffix or {}
  local r = { t = time(), itemID = itemID, name = name, step = "browse",
    browse = { versions = {}, pages = 0 }, bare = { byKey = {}, rows = {}, events = {}, pages = {}, rowCount = 0 } }
  run = r
  p.suffix[#p.suffix + 1] = r
  while #p.suffix > RUNS_CAP do table.remove(p.suffix, 1) end
  print("AHLP suffix " .. itemID .. ": browsing \"" .. name .. "\", then the bare-key search; don't search meanwhile")
  whenReady(r, function()
    if not api("SendBrowseQuery", { searchString = name, sorts = sorts(), filters = {}, itemClassFilters = {} }) then
      return bareStep(r)
    end
    after(TIMEOUT, function() if run == r and r.step == "browse" then r.browse.timeout = true; bareStep(r) end end)
  end)
end

ns.commands.suffix = function(rest)
  local id = tonumber((rest or ""):match("item:(%d+)") or (rest or ""):match("^(%d+)$"))
  if not id then print("/ahlprobe suffix <itemID or shift-clicked item link>"); return end
  if not ahOpen() then print("AHLP: open the auction house first"); return end
  if run and run.step ~= "done" and time() - run.t < 30 then print("AHLP: a suffix run is still going"); return end
  start(id)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, a1)
  local r = run
  if not r or r.step == "done" then return end
  local ok, err = pcall(function()
    if e == "AUCTION_HOUSE_CLOSED" then finish(r, "closed")
    elseif e:match("^AUCTION_HOUSE_BROWSE") then if r.step == "browse" then readBrowse(r) end
    elseif r.step == "bare" then onSearchResults(r, e, a1) end
  end)
  if not ok then ns.log("probe_error", { topic = "suffix", event = e, err = tostring(err) }) end
end)
