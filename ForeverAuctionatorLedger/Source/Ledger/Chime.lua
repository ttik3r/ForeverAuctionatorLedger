-- Deal chime (AHL-218): one short sound when a new deal shows up while the Auction House is open. Two sources:
-- new Sniper hits that pass Trust filtering (Sniper.OnUpdate "hits": low-trust hits stay silent unless Show risky is
-- on), and new Sniper picks after a finished SniperPicks walk that an Auctionator scan caused (SniperPicks.Subscribe;
-- the price data stamp moved since the last walk). It plays one sound and nothing else: no purchase, no search.
-- Settings > Chat & alerts > Chime when a new deal shows up (settings.dealChime, default on).
--
-- A deal chimes once per session: the seen set is keyed hit:itemID:unitPrice:auctionID and pick:itemID:unitPrice, so
-- the same listing never chimes twice, a new price does. The first pass after login and after each AH open only
-- fills the set (a Sniper scan for hits, a picks walk for picks). At most one chime per Sniper scan or picks walk,
-- and C.GAP seconds between chimes.
--
-- API
--   Enabled(s)      s = db.settings: the chime is on (anything but false).
--   OnSniper(kind)  the Sniper.OnUpdate handler: "open" starts a new silent first pass, "start" a scan, "hits" new rows.
--   OnWalk()        the SniperPicks.Subscribe handler: a walk finished.
--   Reset()         forget the seen set and the passes (tests).
local A = AHLedger
local C = {}
A.Chime = C

C.GAP = 5                              -- seconds between two chimes
C.SOUND_KEY = "LOOT_WINDOW_COIN_SOUND" -- SOUNDKIT name: the coin-pouring loot sound
C.SOUND_ID = 891                       -- the same sound by number, for a client whose SOUNDKIT lacks the name
C.CHANNEL = "Master"

local seen = {}      -- key -> true
local seeded = {}    -- "hits" / "picks" -> the first pass since the AH opened is done
local scanSilent     -- the running Sniper scan is a first pass (nothing seen yet): it fills the set, never chimes
local scanChimed     -- the running Sniper scan has chimed
local picksStamp     -- History.Stamp() at the last finished walk
local lastAt         -- clock of the last chime

local function now() return (GetTime or time)() end

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or nil
end

function C.Enabled(s) return s ~= nil and s.dealChime ~= false end

function C.Reset()
  seen, seeded, scanSilent, scanChimed, picksStamp, lastAt = {}, {}, nil, nil, nil, nil
end

local function ready()
  return C.Enabled(settings()) and A.Sniper and A.Sniper.Ready()
end

-- The sound, unless one played less than C.GAP seconds ago. true when it played.
local function play()
  if type(PlaySound) ~= "function" then return false end
  local t = now()
  if lastAt and t - lastAt < C.GAP then return false end
  local id = type(SOUNDKIT) == "table" and SOUNDKIT[C.SOUND_KEY]
  if type(id) ~= "number" or id <= 0 then id = C.SOUND_ID end
  lastAt = t
  return pcall(PlaySound, id, C.CHANNEL) == true
end

-- Adds the keys not seen yet; true when there was one.
local function mark(keys)
  local new = false
  for _, k in ipairs(keys) do
    if not seen[k] then seen[k] = true; new = true end
  end
  return new
end

local function hitKeys()
  local ok, hits = pcall(A.Sniper.Hits)
  if not (ok and type(hits) == "table") then return {} end
  if A.Trust then hits = A.Trust.Filter(hits, A.Trust.ShowRisky(settings())) end
  local keys = {}
  for _, h in ipairs(hits) do
    if type(h) == "table" and h.itemID and h.unitPrice then
      keys[#keys + 1] = "hit:" .. h.itemID .. ":" .. h.unitPrice .. ":" .. tostring(h.auctionID or 0)
    end
  end
  return keys
end

function C.OnSniper(kind)
  if kind == "open" then
    seeded, scanSilent, scanChimed, picksStamp = {}, nil, nil, nil
  elseif kind == "start" then
    scanSilent = not seeded.hits
    seeded.hits = true
    scanChimed = false
  elseif kind == "hits" then
    local new = mark(hitKeys())
    if new and scanSilent == false and not scanChimed and ready() and play() then scanChimed = true end
  end
end

function C.OnWalk()
  if not (A.SniperPicks and A.Sniper and A.Sniper.Ready()) then return end
  local ok, rows = pcall(A.SniperPicks.Compute)
  if not (ok and type(rows) == "table") then return end
  local stamp, follows = nil, false
  if A.History and A.History.Stamp then
    local okS, s, f = pcall(A.History.Stamp)
    if okS then stamp, follows = s, f end
  end
  local keys = {}
  for _, r in ipairs(rows) do
    if type(r) == "table" and r.itemID and r.current then keys[#keys + 1] = "pick:" .. r.itemID .. ":" .. r.current end
  end
  -- A walk counts as caused by a scan when the price data moved; with no stamp to follow, any walk may be.
  local caused = seeded.picks and (not follows or stamp ~= picksStamp)
  picksStamp = stamp
  seeded.picks = true
  if mark(keys) and caused and ready() then play() end
end

A.Sniper.OnUpdate(function(kind) C.OnSniper(kind) end)
A.SniperPicks.Subscribe(function() C.OnWalk() end)

-- Walks only run when something asks for the picks (a page, a Scan). After an Auctionator scan, ask once now and once
-- when the walk's TTL has passed, so the chime does not wait for a page to be open.
local function kick()
  if A.Sniper.Ready() and C.Enabled(settings()) then pcall(A.SniperPicks.Compute) end
end

A.OnReady(function()
  local H = A.History
  if not (H and H.RegisterForScanComplete and C_Timer and C_Timer.After) then return end
  H.RegisterForScanComplete(function()
    C_Timer.After(1, kick)
    C_Timer.After(A.SniperPicks.TTL + 1, kick)
  end)
end)
