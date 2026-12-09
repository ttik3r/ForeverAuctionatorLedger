-- Tests for the deal chime's taskbar flash and the fade while moving (FAL-296). Fake frames and clients; loaded by
-- tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local WF, C = A.UI.WindowFade, A.Chime

  -- ## Taskbar flash
  local realFlash, realPlay, realKit, realTime = FlashClientIcon, PlaySound, SOUNDKIT, GetTime
  local flashes, played, clock = 0, 0, 9000
  FlashClientIcon = function() flashes = flashes + 1 end
  PlaySound = function() played = played + 1 end
  SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 891 }
  GetTime = function() return clock end
  local realHits, realTimer = A.Sniper.Hits, C_Timer
  C_Timer = { After = function() end }
  local hits = {}
  A.Sniper.Hits = function() return hits end
  local function hit(id) return { itemID = id, unitPrice = 100, auctionID = id, trust = { level = "high" } } end
  local function scan(list) clock = clock + 10; C.OnSniper("start"); hits = list; C.OnSniper("hits") end
  fresh(); C.Reset()
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  eq(C.FlashOn(A.DB.Get().settings), false, "flash: off in a fresh save")
  scan({ hit(1) }); scan({ hit(1), hit(2) })
  eq(played, 1, "flash: the chime played"); eq(flashes, 0, "flash: off, no flash")
  A.DB.Get().settings.flashOnDeal = true
  scan({ hit(1), hit(2), hit(3) })
  eq(played, 2, "flash: the chime played again"); eq(flashes, 1, "flash: on, one flash with the chime")
  clock = clock + 1; C.OnSniper("start"); hits = { hit(1), hit(2), hit(3), hit(5) }; C.OnSniper("hits") -- 1 s after the last chime: inside the gap
  eq(played, 2, "flash: no sound inside the gap either")
  eq(flashes, 1, "flash: a deal inside the chime gap does not flash again")
  FlashClientIcon = nil
  scan({ hit(1), hit(2), hit(3), hit(4) })
  eq(played, 3, "flash: a client without FlashClientIcon still chimes")
  A.DB.Get().settings.flashOnDeal = nil
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); C.Reset()
  FlashClientIcon, PlaySound, SOUNDKIT, GetTime = realFlash, realPlay, realKit, realTime
  A.Sniper.Hits, C_Timer = realHits, realTimer

  -- ## Fade while moving
  local function frame(alpha)
    local f = { alpha = alpha or 1, shown = false, hooks = {}, scripts = {} }
    function f:GetAlpha() return self.alpha end
    function f:SetAlpha(a) self.alpha = a end
    function f:IsShown() return self.shown end
    function f:HookScript(k, fn) self.hooks[k] = self.hooks[k] or {}; table.insert(self.hooks[k], fn) end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:GetScript(k) return self.scripts[k] end
    function f:Show() self.shown = true; for _, fn in ipairs(self.hooks.OnShow or {}) do fn() end end
    function f:Hide() self.shown = false; for _, fn in ipairs(self.hooks.OnHide or {}) do fn() end end
    return f
  end
  local realCF, realSpeed = CreateFrame, GetUnitSpeed
  local driver
  CreateFrame = function() driver = frame(); return driver end
  local speed = 0
  GetUnitSpeed = function() return speed end
  local function tick(dt) if driver and driver.scripts.OnUpdate then driver.scripts.OnUpdate(driver, dt or 0.3) end end

  fresh()
  local st = A.DB.Get().settings
  local main, side = frame(0.9), frame(1)
  WF.Watch(main); WF.Watch(side)
  eq(WF.Enabled(st), false, "fade: off in a fresh save"); eq(WF.Pct(st), 40, "fade: 40% by default")
  main:Show()
  eq(driver, nil, "fade: off, nothing is created or polled")
  st.fadeMoving = true
  WF.Update()
  speed = 5; tick()
  eq(main.alpha, 0.4, "fade: moving, the shown window fades to the setting")
  eq(WF.Faded(), true, "fade: faded")
  side:Show(); tick()
  eq(side.alpha, 0.4, "fade: a second window shown while moving fades too")
  speed = 0; tick()
  eq(main.alpha, 0.9, "fade: stopped, back to the window's own alpha, not 1")
  eq(side.alpha, 1, "fade: the other window is back too")
  st.fadeMovingPct = 25; speed = 3; tick()
  eq(main.alpha, 0.25, "fade: the percent setting applies")
  st.fadeMovingPct = 5; eq(WF.Pct(st), 40, "fade: an out-of-range percent falls back to 40")
  st.fadeMovingPct = nil
  -- hiding the windows while faded stops the polling and restores them
  side:Hide(); eq(driver.scripts.OnUpdate ~= nil, true, "fade: one window still shown, still polling")
  main:Hide()
  eq(driver.scripts.OnUpdate, nil, "fade: all windows hidden, no OnUpdate work")
  eq(main.alpha, 0.9, "fade: hiding while faded restores the alpha"); eq(WF.Faded(), false, "fade: not faded")
  speed = 5; tick(5)
  eq(main.alpha, 0.9, "fade: a hidden window is never faded")
  -- show again while still moving: polling restarts
  main:Show(); tick()
  eq(main.alpha, 0.4, "fade: shown again while moving, faded on the next check")
  -- turning it off restores at once and stops polling
  st.fadeMoving = nil; WF.Update()
  eq(main.alpha, 0.9, "fade: turned off, restored"); eq(driver.scripts.OnUpdate, nil, "fade: turned off, no polling")
  -- turned off elsewhere (a settings reset or profile switch, no Update call): the next check restores and stops
  st.fadeMoving = true; WF.Update(); speed = 5; tick()
  eq(main.alpha, 0.4, "fade: on again, faded")
  st.fadeMoving = nil; tick()
  eq(main.alpha, 0.9, "fade: off elsewhere, restored on the next check")
  eq(driver.scripts.OnUpdate, nil, "fade: off elsewhere, polling stops")
  main:Hide()
  CreateFrame, GetUnitSpeed = realCF, realSpeed
end
