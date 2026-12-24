-- The sale, won and undercut cards (centred on the stack's line since AGB-599) sit flush against any screen edge or corner (AGB-485): the stack hangs from the corner
-- nearest to where it is dropped and grows away from that edge, however wide or tall it is. The cards wear the skin's title
-- plaque frame on all four sides (AGB-607: Stone a bronze bevel, Classic the tooltip border, the others a thin line), are
-- 25% larger than the game's own highlight text, wrap a long item name instead of cutting it, and a
-- sale reads "2s 75c · mail in ~1h" without "after the cut".
local SILK, LINEN = 4306, 2589
local EV = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"
local LONG = "Hand-Stitched Enchanted Mageweave Bolt of the Eternal Winter Spirit Which Never Fits"

local function cards(P)
  local out = {}
  for _, f in ipairs(P.A.UI.AlertCard.Shown()) do out[#out + 1] = f end
  return out
end

local function plain(P, fs) return P.Ids.plain(fs:GetText() or "") end

-- Every card lies wholly on the screen; returns the list.
local function onScreen(P, what)
  local sw, sh = UIParent:GetRight(), UIParent:GetTop()
  for i, f in ipairs(cards(P)) do
    P.expect(f:GetLeft() >= -0.5 and f:GetRight() <= sw + 0.5 and f:GetBottom() >= -0.5 and f:GetTop() <= sh + 0.5,
      what .. ": card " .. i .. " stays on the screen",
      ("%d,%d to %d,%d of a %dx%d screen"):format(f:GetLeft(), f:GetBottom(), f:GetRight(), f:GetTop(), sw, sh))
  end
end

return {
  name = "agb-485-toast-edge",
  title = "The sold, won and undercut cards sit flush in every corner of the screen, wrap long names and wear the skin's frame",
  covers = { "agb-485-toast-edge" },
  features = { "Alerts and chat" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local AC = A.UI.AlertCard
    local U = A.Util
    local sw, sh = UIParent:GetRight(), UIParent:GetTop()

    P.game("the game's BackdropTemplate, which Classic's tooltip border needs; an own auction of Silk Cloth, 1 for 2s 90c; sounds are muted", function()
      BackdropTemplateMixin = BackdropTemplateMixin or {}
      P.PG.templates.BackdropTemplate = P.PG.templates.BackdropTemplate or { apply = function(f)
        function f:SetBackdrop(b) self.backdrop = b end
        function f:SetBackdropBorderColor(r, g, b, a) self.backdropBorder = { r, g, b, a } end
      end }
      P.db().owned = { [U.Char()] = { t = time(), list = {
        { auctionID = 77, itemID = SILK, qty = 1, buyout = 290, status = 0, ilvl = 0, suffix = 0 } } } }
      P.db().settings.alertSound = false
      A.Alerts.Reset()
    end)

    P.step("a sale reads the money and the wait, without \"after the cut\"")
    P.event(EV, 4, "Silk Cloth", 77)
    local first = cards(P)[1]
    if not P.expect(first, "the sale shows a card") then return end
    P.eq(plain(P, first.detail), P.Ids.plain(U.Coins(math.floor(A.Market.AfterCut(290))) .. " · mail in ~1h"),
      "the sale line is the money after the cut, then the wait")
    P.expect(not P.sees("after the cut"), "nothing says after the cut")

    P.step("the card is 25% larger than the game's highlight text")
    local _, base = GameFontHighlight:GetFont()
    local _, big = first.title:GetFont()
    P.expect(math.abs(big - base * 1.25) <= 1, "the title is 25% larger: " .. tostring(big) .. " against " .. tostring(base))
    local _, baseSmall = GameFontHighlightSmall:GetFont()
    local _, bigSmall = first.detail:GetFont()
    P.expect(math.abs(bigSmall - baseSmall * 1.25) <= 1, "the line under it is 25% larger: " .. tostring(bigSmall) .. " against " .. tostring(baseSmall))

    P.step("the border is the skin's title plaque frame on all four sides in every skin")
    local function near(a, b) return math.abs(a - b) < 0.5 end
    for _, skin in ipairs(A.UI.Themes.order) do
      P.skin(skin)
      local p, sp = first.panel, A.UI.Skin.theme.plaque
      local tip = p.tip and p.tip:IsShown()
      local cl, cb, cw, ch = first:GetRect()
      if sp.edge == "tooltip" then
        if P.expect(tip, skin .. ": the card wears the stock tooltip border") then
          local l, b, w, h = p.tip:GetRect()
          P.expect(near(l, cl) and near(b, cb) and near(w, cw) and near(h, ch), skin .. ": the tooltip border lies on all four edges of the card")
        end
      else
        P.expect(not tip, skin .. ": no tooltip border")
        local e = p.edge
        if sp.edge == "bevel" then
          P.expect(e.kind == "bevel" and e.c1 == sp.light and e.c2 == sp.dark and e.innerColor == sp.trim,
            skin .. ": the card's border is the plaque's bevel and trim", tostring(e.kind))
        else
          P.expect(e.kind == "line" and e.c1 == sp.border, skin .. ": the card's border is the plaque's even line", tostring(e.kind))
        end
        local fl, fb, fw, fh = p.bg:GetRect()
        P.expect(near(fl, cl) and near(fb, cb) and near(fw, cw) and near(fh, ch), skin .. ": the fill covers the card up to the border")
      end
    end
    P.skin("stone")
    P.click(first)

    P.step("a long item name wraps onto a second line inside the card instead of being cut")
    P.wait(3)
    P.event(EV, 2, LONG, 9)
    local card = cards(P)[1]
    if not P.expect(card, "the win shows a card") then return end
    local line = math.ceil(select(2, card.title:GetFont()) or 12) + 2
    P.expect(card.title:GetHeight() >= 2 * line - 1, "the name takes two lines: " .. card.title:GetHeight() .. " high for a " .. line .. " line")
    P.expect(plain(P, card.title):find(LONG, 1, true), "the whole name is in the title", plain(P, card.title))
    P.expect(card:GetWidth() <= AC.W + 0.5, "the card stays within its widest, " .. AC.W)
    P.expect(card.title:GetBottom() >= card:GetBottom() and card.detail:GetBottom() >= card:GetBottom(), "the text ends inside the card")
    P.look("Wrapped card")
    P.click(card)

    -- Fills the stack with five cards of different widths: short, long, short, long, short.
    local function stack()
      for i = 1, AC.MAX do
        P.game("a card " .. i, function()
          AC.Show({ kind = (i % 2 == 0) and "won" or "sold", name = (i % 2 == 0) and LONG or "Silk Cloth", itemID = SILK, count = i,
            detail = "2s 75c · mail in ~1h" })
        end)
      end
    end
    -- Drops the stack's first card past a corner of the screen by dragging it there.
    local function dropAt(h, v)
      local f = cards(P)[1]
      local dx = (h == "LEFT" and -1 or 1) * sw
      local dy = (v == "TOP" and 1 or -1) * sh
      P.drag(f, dx, dy)
    end

    for _, corner in ipairs({ { "TOP", "LEFT" }, { "TOP", "RIGHT" }, { "BOTTOM", "LEFT" }, { "BOTTOM", "RIGHT" } }) do
      local v, h = corner[1], corner[2]
      local name = v .. h
      P.step("the stack dropped at the " .. name:lower() .. " corner hangs flush from it")
      P.game("clear the cards", function() for _, f in ipairs(cards(P)) do AC.Close(f) end; P.db().settings.alertPos = nil end)
      stack()
      P.wait(1)
      dropAt(h, v)
      local pos = P.db().settings.alertPos
      P.eq(pos and pos.point, v, "the spot hangs from the " .. v:lower() .. " edge")
      P.game("the next stack of cards arrives", function() for _, f in ipairs(cards(P)) do AC.Close(f) end end)
      stack()
      P.wait(1)
      local list = cards(P)
      P.eq(#list, AC.MAX, "the stack shows " .. AC.MAX .. " cards")
      onScreen(P, name)
      -- the widest card sits against the side edge, and every card is centred on the stack's line (AGB-599)
      local near = list[1]
      local widest = list[1]
      for _, f in ipairs(list) do if f:GetWidth() > widest:GetWidth() then widest = f end end
      if h == "LEFT" then P.expect(math.abs(widest:GetLeft()) < 0.5, name .. ": the widest card is flush with the left edge", tostring(widest:GetLeft()))
      else P.expect(math.abs(widest:GetRight() - sw) < 0.5, name .. ": the widest card is flush with the right edge", tostring(widest:GetRight())) end
      for i, f in ipairs(list) do
        P.expect(math.abs((f:GetLeft() + f:GetRight()) / 2 - (widest:GetLeft() + widest:GetRight()) / 2) < 0.5,
          name .. ": card " .. i .. " is centred on the stack's line")
      end
      if v == "TOP" then
        P.expect(math.abs(near:GetTop() - sh) < 0.5, name .. ": the first card is flush with the top edge", tostring(near:GetTop()))
        P.expect(list[#list]:GetTop() < near:GetTop(), name .. ": the stack grows down, away from the edge")
      else
        P.expect(math.abs(near:GetBottom()) < 0.5, name .. ": the first card is flush with the bottom edge", tostring(near:GetBottom()))
        P.expect(list[#list]:GetBottom() > near:GetBottom(), name .. ": the stack grows up, away from the edge")
      end
      P.look("Stack at the " .. name:lower() .. " corner")
    end

    P.step("on a narrow, short screen the stack still fits")
    P.game("the stack is dropped at the bottom right and the screen shrinks to 640x400", function()
      UIParent:SetSize(640, 400)
      AC.Restack()
    end)
    P.wait(1)
    sw, sh = UIParent:GetRight(), UIParent:GetTop()
    onScreen(P, "small screen")
  end,
}
