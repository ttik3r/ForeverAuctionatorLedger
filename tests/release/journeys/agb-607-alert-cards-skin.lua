-- Sold, won and undercut cards wear the skin (AGB-607): a returning player picked Terminal and the Large text in Settings > Look,
-- logs in again and the first card of the session, before the Ledger window was ever opened, already has that skin's frame and
-- text size. Then the player switches skins in Settings > Look and every card is framed like the title plaque of that skin:
-- Stone a bronze bevel with grain, Classic the tooltip border, Terminal and EllesmereUI a thin line; a card on screen follows too.
local SILK, LINEN = 4306, 2589
local EV = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"

local function cards(P) return P.A.UI.AlertCard.Shown() end

local function near(a, b) return math.abs(a - b) < 0.5 end

-- The frame look of one card in `skin`: what the player sees of the box around the text.
local function frame(P, f, skin, what)
  local p = f.panel
  local tip = p.tip and p.tip:IsShown()
  local e = p.edge
  local cl, cb, cw, ch = f:GetRect()
  local bl, bb, bw, bh = p.bg:GetRect()
  if skin == "stone" then
    P.expect(e.kind == "bevel", what .. ": a bevel edge", tostring(e.kind))
    P.expect(not tip, what .. ": no tooltip border")
    P.expect(e.c1 and e.c2 and e.c1[1] > 0.6 and e.c1[1] > e.c1[3] + 0.2 and e.c2[1] < 0.2,
      what .. ": bronze light edge over a dark one")
    P.expect(e.innerColor ~= nil, what .. ": with its inner trim line")
    P.expect(p.tile:IsShown(), what .. ": the stone grain shows")
    P.expect(near(bl, cl) and near(bb, cb) and near(bw, cw) and near(bh, ch), what .. ": the fill covers the card")
  elseif skin == "blizzard" then
    if not P.expect(tip, what .. ": the tooltip border shows") then return end
    P.expect(tostring(p.tip.backdrop and p.tip.backdrop.edgeFile):find("UI%-Tooltip%-Border"), what .. ": it is the stock tooltip border",
      tostring(p.tip.backdrop and p.tip.backdrop.edgeFile))
    local tl, tb, tw, th = p.tip:GetRect()
    P.expect(near(tl, cl) and near(tb, cb) and near(tw, cw) and near(th, ch), what .. ": the border lies on the card's edges")
    P.expect(near(bl, cl + 3) and near(bb, cb + 3) and near(bw, cw - 6) and near(bh, ch - 6), what .. ": the fill sits inside the border")
    P.expect(not p.tile:IsShown(), what .. ": no grain")
  else
    P.expect(e.kind == "line", what .. ": a thin line edge", tostring(e.kind))
    P.expect(not tip, what .. ": no tooltip border")
    P.expect(not p.tile:IsShown(), what .. ": no grain")
    P.expect(near(bl, cl) and near(bb, cb) and near(bw, cw) and near(bh, ch), what .. ": the fill covers the card")
  end
end

-- A sold, a won and an undercut card in a row, each checked; every card is closed by a click afterwards.
local function threeCards(P, skin, unit)
  local A, U = P.A, P.A.Util
  P.game("an own Silk Cloth auction; sounds are muted", function()
    local me = U.Char()
    P.db().owned = { [me] = { t = time(), list = {
      { auctionID = 77, itemID = SILK, qty = 20, buyout = 40200, status = 0, ilvl = 0, suffix = 0 },
      { auctionID = 31, itemID = LINEN, qty = 10, buyout = 3000, status = 0, ilvl = 0, suffix = 0 },
    } } }
    P.db().settings.alertSound = false
    A.Alerts.Reset()
  end)
  P.event(EV, 4, "Silk Cloth", 77)
  P.event(EV, 2, "Expert Cookbook", 50)
  P.game("Auctionator finishes a scan: the lowest Linen Cloth is " .. unit .. " copper", function()
    local row = { replicateInfo = {} }
    row.replicateInfo[3], row.replicateInfo[10], row.replicateInfo[17] = 1, unit, LINEN
    Auctionator.EventBus:Fire(nil, Auctionator.FullScan.Events.ScanComplete, { row })
  end)
  local list = cards(P)
  if not P.expect(#list == 3, skin .. ": three cards show, a sold, a won and an undercut: " .. #list) then return end
  for _, f in ipairs(list) do
    local kind = P.Ids.plain(f.title:GetText() or ""):match("^(%a+):")
    frame(P, f, skin, skin .. " " .. tostring(kind) .. " card")
  end
  P.look(skin .. " cards")
  for i = #list, 1, -1 do P.click(list[i]) end
  P.eq(#cards(P), 0, skin .. ": the cards close on a click")
  P.wait(3)
end

local function chooseSkin(P, name)
  local page = P.view().pages.settings
  P.settingsCard("everyday", "look")
  local ctl = page.keys.skin.control
  P.expect(ctl, "Settings > Look has the skin menu")
  P.choose(ctl, P.A.UI.Themes[name].label)
  P.eq(P.A.DB.Get().settings.skin, name, "the skin is saved: " .. name)
end

return {
  name = "agb-607-alert-cards-skin",
  title = "A returning player's first card already wears their skin and text size; each skin frames the cards like its title plaque",
  covers = { "agb-607-alert-cards-skin" },
  features = { "Alerts and chat" },
  boot = { pro = false },
  phases = {
    function(P)
      local A = P.A
      local SE = A.Settings
      P.step("the player picks the Terminal skin and the Large text in Settings > Look")
      P.open("settings")
      local page = P.view().pages.settings
      chooseSkin(P, "terminal")
      P.settingsCard("everyday", "look")
      P.click({ text = SE.TEXT_SIZES[4].label, within = page.scroll })
      P.eq(A.DB.Get().settings.textSize, "large", "the Large text size is saved")
    end,
    function(P)
      local A, S = P.A, P.A.UI.Skin
      local AC = A.UI.AlertCard

      P.step("a new session: the Ledger window was never opened, nothing has applied the saved skin yet")
      -- The mock client opens the window as it boots; a login before any view was built is put back by hand: the window
      -- closed and unbuilt skin state (the default skin, the normal text size, no view activated).
      P.game("back to a login before the Ledger window was ever opened", function()
        local w = A.UI.GetWindow and A.UI.GetWindow()
        if w then w:Hide() end
        S.activated = nil
        S.Apply("stone")
        S.ApplyTextSize(0)
      end)
      local w = A.UI.GetWindow and A.UI.GetWindow()
      P.expect(not (w and w:IsShown()), "the Ledger window is not open")
      P.expect(not S.activated, "no view has been built yet")
      P.eq(A.DB.Get().settings.skin, "terminal", "the saved skin is Terminal")
      P.eq(A.DB.Get().settings.textSize, "large", "the saved text size is Large")
      P.expect(S.theme.name ~= "terminal", "the skin in use is still the default: " .. tostring(S.theme.name))
      local _, base0 = S.Fonts.base:GetFont()

      P.game("the game's BackdropTemplate, which Classic's tooltip border needs; an own Silk Cloth auction; sounds muted", function()
        BackdropTemplateMixin = BackdropTemplateMixin or {}
        P.PG.templates.BackdropTemplate = P.PG.templates.BackdropTemplate or { apply = function(f)
          function f:SetBackdrop(b) self.backdrop = b end
          function f:SetBackdropBorderColor(r, g, b, a) self.backdropBorder = { r, g, b, a } end
        end }
        P.db().owned = { [A.Util.Char()] = { t = time(), list = {
          { auctionID = 77, itemID = SILK, qty = 20, buyout = 40200, status = 0, ilvl = 0, suffix = 0 } } } }
        P.db().settings.alertSound = false
        A.Alerts.Reset()
      end)

      P.step("the first card of the session wears the saved skin's frame and the saved text size")
      P.event(EV, 4, "Silk Cloth", 77)
      local list = cards(P)
      if not P.expect(#list == 1, "a sale shows one card: " .. #list) then return end
      local f = list[1]
      P.eq(S.theme.name, "terminal", "the card applied the saved skin")
      frame(P, f, "terminal", "first card in the saved Terminal skin")
      local _, base1 = S.Fonts.base:GetFont()
      local _, ts = f.title:GetFont()
      P.expect(base1 > base0 and math.abs(ts - 1.25 * base1) < 0.1,
        "the card text follows the saved Large size: base " .. base0 .. " to " .. base1 .. ", title " .. ts)
      P.eq(S.textOffset, A.Settings.TextOffset(A.DB.Get().settings), "the text size offset is the saved one")
      P.look("First card, before the window was opened")
      P.expect(not (A.UI.GetWindow and A.UI.GetWindow() and A.UI.GetWindow():IsShown()), "the Ledger window is still closed")

      P.step("the player opens Settings > Look and switches skins; the card on screen follows each switch")
      P.open("settings")
      for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
        chooseSkin(P, skin)
        P.eq(S.theme.name, skin, "the window draws the " .. skin .. " skin")
        frame(P, f, skin, "the card on screen after the switch to " .. skin)
      end
      P.click(f)

      P.step("a new sold, won and undercut card in each skin is framed like that skin's plaque")
      local unit = 260
      P.wait(3)
      for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
        chooseSkin(P, skin)
        unit = unit - 50
        threeCards(P, skin, unit)
      end

      P.step("EllesmereUI hands over its look; its skin frames the cards with a thin line too")
      P.game("EllesmereUI hands the add-on its facade", function()
        A.Ellesmere.Attach({
          GetFont = function() return "Fonts\\FRIZQT__.TTF", "" end,
          GetAccentColor = function() return 0.9, 0.3, 0.6 end,
          GetPanelColor = function() return 0.1, 0.1, 0.12, 0.92 end,
        })
      end)
      P.expect(A.Ellesmere.Loaded(), "EllesmereUI is attached")
      chooseSkin(P, "ellesmere")
      P.eq(S.theme.name, "ellesmere", "the window draws the EllesmereUI skin")
      threeCards(P, "ellesmere", 50)

      P.step("the cards are at the front: the window stays under them")
      P.event(EV, 4, "Silk Cloth", 77)
      P.expect(cards(P)[1]:GetFrameStrata() == "DIALOG", "a card sits above the Ledger window")
      P.click(cards(P)[1])
    end,
  },
}
