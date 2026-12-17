-- Deal chime (AHL-218): one short sound when a new deal shows up while the Auction House is open. Two sources:
-- new Sniper hits the buy list may show (Sniper.OnUpdate "hits", Sniper.Shown: low-trust hits stay silent unless Show
-- risky is on, hits under the minimum deal profit stay silent), and new Sniper picks after a finished SniperPicks walk that an Auctionator scan caused (SniperPicks.Subscribe;
-- an Auctionator scan finished since the last walk; SniperPicks.Shown: low-trust picks stay silent too). It plays one sound and nothing else: no purchase, no search.
-- Settings > Prices and deals > Deals and the Sniper: Chime when a new deal shows up (settings.dealChime, default on). With Flash the taskbar
-- icon (settings.flashOnDeal, default off) each chime also calls FlashClientIcon, when the client has it.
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
--   OnScanComplete() Auctionator finished a scan (History.RegisterForScanComplete).
--   Reset()         forget the seen set and the passes (tests).
local A = FAL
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
local scanDone      -- an Auctionator scan finished since the last picks walk
local lastAt         -- clock of the last chime

local function now() return (GetTime or time)() end

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or nil
end

function C.Enabled(s) return s ~= nil and s.dealChime ~= false end
function C.FlashOn(s) return s ~= nil and s.flashOnDeal == true end

function C.Reset()
  seen, seeded, scanSilent, scanChimed, scanDone, lastAt = {}, {}, nil, nil, nil, nil
end

local function ready()
  return C.Enabled(settings()) and A.Sniper and A.Sniper.Ready()
end

-- The sound, unless one played less than C.GAP seconds ago, and the taskbar flash when it is on. true when the
-- sound played.
local function play()
  local t = now()
  if lastAt and t - lastAt < C.GAP then return false end
  lastAt = t
  if C.FlashOn(settings()) and type(FlashClientIcon) == "function" then pcall(FlashClientIcon) end
  if type(PlaySound) ~= "function" then return false end
  local id = type(SOUNDKIT) == "table" and SOUNDKIT[C.SOUND_KEY]
  if type(id) ~= "number" or id <= 0 then id = C.SOUND_ID end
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
  hits = A.Sniper.Shown(hits)
  local keys = {}
  for _, h in ipairs(hits) do
    if type(h) == "table" and h.itemID and h.unitPrice then
      keys[#keys + 1] = "hit:" .. h.itemID .. ":" .. h.unitPrice .. ":" .. tostring(h.auctionID or 0)
    end
  end
  return keys
end

local function picksKeys(rows)
  local keys = {}
  for _, r in ipairs(rows) do
    if type(r) == "table" and r.itemID and r.current then keys[#keys + 1] = "pick:" .. r.itemID .. ":" .. r.current end
  end
  return keys
end

-- The AH opened: the picks as they stand now fill the set, so the first walk after a scan can chime. A walk still
-- running seeds the set itself when it finishes.
local function seedPicks()
  if not (A.Sniper.Ready() and C.Enabled(settings())) then return end
  local ok, rows, st = pcall(A.SniperPicks.Shown)
  if ok and type(rows) == "table" and not (st and st.pending) and not seeded.picks then
    mark(picksKeys(rows))
    seeded.picks = true
  end
end

function C.OnSniper(kind)
  if kind == "open" then
    seeded, scanSilent, scanChimed, scanDone = {}, nil, nil, nil
    if C_Timer and C_Timer.After then C_Timer.After(1, seedPicks) end
  elseif kind == "start" then
    local on = C.Enabled(settings())
    scanSilent = not (on and seeded.hits)
    seeded.hits = on
    scanChimed = false
  elseif kind == "hits" then
    if not C.Enabled(settings()) then return end
    local new = mark(hitKeys())
    if new and scanSilent == false and not scanChimed and ready() and play() then scanChimed = true end
  end
end

-- A walk finished. It chimes only when an Auctionator scan finished since the last walk (C.OnScanComplete), not after
-- any other Auctionator data update such as a single search.
function C.OnWalk()
  if not (A.SniperPicks and A.Sniper and A.Sniper.Ready()) then return end
  if not C.Enabled(settings()) then seeded.picks, scanDone = nil, nil; return end
  local ok, rows = pcall(A.SniperPicks.Shown)
  if not (ok and type(rows) == "table") then return end
  local caused = seeded.picks and scanDone
  scanDone = nil
  seeded.picks = true
  if mark(picksKeys(rows)) and caused then play() end
end

-- Auctionator finished a scan. Walks only run when something asks for the picks (a page, a Scan), so ask once now and
-- once when the walk's TTL has passed: the chime does not wait for a page to be open.
local function kick()
  if A.Sniper.Ready() and C.Enabled(settings()) then pcall(A.SniperPicks.Compute) end
end

function C.OnScanComplete()
  scanDone = true
  if C_Timer and C_Timer.After then
    C_Timer.After(1, kick)
    C_Timer.After(A.SniperPicks.TTL + 1, kick)
  end
end

A.Sniper.OnUpdate(function(kind) C.OnSniper(kind) end)
A.SniperPicks.Subscribe(function() C.OnWalk() end)

A.OnReady(function()
  local H = A.History
  if H and H.RegisterForScanComplete then H.RegisterForScanComplete(C.OnScanComplete) end
end)
