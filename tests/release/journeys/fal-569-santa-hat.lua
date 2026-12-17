-- FAL-569: the goblin wears a Santa hat for the Feast of Winter Veil (December 16 to January 2 by the computer's date,
-- read when the add-on loads) and gets his top hat back on the first login after the holiday, with no setting to flip.
-- Where: the window's portrait, the minimap button and the Auction House panel's goblin tab.
--
-- The add-on reads the date once, at load, so each date is a login: one phase per date, each on the save of the phase before
-- (the days go by in order). The computer's date is a game-level mock: boot.clock starts the clock the add-on reads
-- through time() and date() at the date of each phase.
local NAME = "fal-569-santa-hat"
local MEDIA = "Interface\\AddOns\\ForeverAuctionatorLedger\\Media\\"
local TOP_HAT, SANTA = MEDIA .. "Goblinomics", MEDIA .. "GoblinomicsSanta"

-- One login per date: when the computer's clock reads that on the login, and what the goblin wears.
local LOGINS = {
  { when = { year = 2026, month = 12, day = 15, hour = 23, min = 59, sec = 30 }, hat = false, label = "December 15, a minute before the holiday" },
  { when = { year = 2026, month = 12, day = 16, hour = 0, min = 0, sec = 0 }, hat = true, label = "December 16, the first moment of the holiday" },
  { when = { year = 2026, month = 12, day = 20, hour = 12, min = 0, sec = 0 }, hat = true, label = "December 20, in the middle of the holiday", skins = true },
  { when = { year = 2027, month = 1, day = 2, hour = 23, min = 59, sec = 30 }, hat = true, label = "January 2, the last minute of the holiday" },
  { when = { year = 2027, month = 1, day = 3, hour = 0, min = 0, sec = 0 }, hat = false, label = "January 3, the day after the holiday" },
}

-- The texture a frame draws (a region of the frame or a field the add-on keeps), when it is on screen.
local function drawn(tex) return tex and tex:IsVisible() and tex:GetTexture() end

-- Every texture region of a frame that draws a goblin head.
local function goblinsOf(frame)
  local found = {}
  for _, r in ipairs({ frame:GetRegions() }) do
    local t = r.GetTexture and r:GetTexture()
    if type(t) == "string" and t:find(MEDIA .. "Goblinomics", 1, true) == 1 then found[#found + 1] = r end
  end
  return found
end

-- The window's portrait, the minimap button and the AH panel's goblin tab each show the hat the date asks for.
local function seeGoblins(P, login, want, where)
  local A = P.A
  P.step(where .. ": the window's portrait")
  local view = P.view()
  P.expect(view.gob and view.gob:IsVisible(), "the goblin logo is on the window")
  P.eq(drawn(view.gob.tex), want, "the head in the window's portrait")

  P.step(where .. ": the minimap button")
  local button = FALMinimapButton
  if P.expect(button and button:IsVisible(), "the minimap button is on the minimap") then
    local heads = goblinsOf(button)
    if P.eq(#heads, 1, "the minimap button draws one goblin head") then
      P.eq(heads[1]:GetTexture(), want, "the head on the minimap button")
    end
  end
  P.look("window with the goblin portrait")
  return view
end

local function seePanel(P, want, where)
  P.step(where .. ": the Auction House panel")
  P.ah(true)
  local panel = P.A.UI.AHPanelFrame()
  if P.expect(panel and panel:IsVisible(), "the Ledger panel is at the auctioneer") then
    P.expect(panel.gob:IsVisible(), "the goblin tab is on the panel")
    P.eq(panel.gob.icon:GetTexture(), want, "the head on the panel's goblin tab")
  end
  P.look("AH panel goblin tab", { panel })
  P.ah(false)
end

local function visit(P, n)
  local login = LOGINS[n]
  local want = login.hat and SANTA or TOP_HAT
  local where = login.label
  P.eq(date("*t").month, login.when.month, "the computer's date is the mocked one: month")
  P.eq(date("*t").day, login.when.day, "the computer's date is the mocked one: day")
  P.eq(P.A.UI.Skin.WinterVeil(), login.hat, "the add-on takes " .. where .. (login.hat and " for the holiday" or " for an ordinary day"))
  P.eq(P.A.UI.GOBLIN, want, "the goblin picture is chosen at the login")

  P.step(where .. ": open the window")
  P.open("ledger")
  P.expect(P.window() and P.window():IsVisible(), "the window opens")
  P.wait(1)
  local view = seeGoblins(P, login, want, where)

  if login.skins then
    -- Every look of the window carries the hat: the flat chrome's corner medallion and the plain button too.
    for _, skin in ipairs({ "blizzard", "terminal" }) do
      P.step(where .. ": the " .. skin .. " skin")
      P.skin(skin)
      view = P.view()
      P.eq(drawn(view.gob.tex), want, "the head on the logo in the " .. skin .. " skin")
      P.look(skin .. " skin logo")
    end
    P.skin("stone")
  end

  seePanel(P, want, where)
  -- The hat is no setting: the player has nothing to flip, and the save holds no trace of it.
  P.eq(P.db().settings.santaHat, nil, "no setting holds the hat")
end

local phases, clocks = {}, {}
for n = 1, #LOGINS do
  phases[n] = function(P) visit(P, n) end
  clocks[n] = LOGINS[n].when
end

return {
  name = NAME,
  title = "A player sees the goblin in his Santa hat from December 16 to January 2 on the window, the minimap button and the AH panel, and in his top hat again after",
  covers = { "fal-569-santa-hat" },
  features = { "How it works" },
  boot = { pro = false, clock = clocks },
  phases = phases,
}
