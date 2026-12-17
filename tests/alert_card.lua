-- The sale, won and undercut cards sit flush against any screen edge or corner with all their text inside, grow away from
-- the edge they are pinned to (since FAL-599, centred sideways), are a quarter larger than before (FAL-485, reported by
-- ttik3r: the card stopped short of the right edge and its text ran off the screen) and wear the skin's title plaque look,
-- from the first card of a session (FAL-607, reported by ttik3r: the cards were never skinned).
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local say = print
dofile("playground/wow/load.lua")
local PG = PG
PG.boot({ seed = 1 })
-- the game's BackdropTemplate, which the mock lacks: Classic's plaque look draws the stock tooltip border with it
BackdropTemplateMixin = BackdropTemplateMixin or {}
PG.templates.BackdropTemplate = PG.templates.BackdropTemplate or { apply = function(f)
  function f:SetBackdrop(b) self.backdrop = b end
  function f:SetBackdropBorderColor(r, g, b, a) self.backdropBorder = { r, g, b, a } end
end }
local A = FAL
local AC, Sk, U = A.UI.AlertCard, A.UI.Skin, A.Util
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1; say("FAIL: " .. msg) end end
local function tick(n) for _ = 1, n * 4 do PG.tick(0.25) end end
local function noErrors(stage)
  for _, e in ipairs(PG.errors) do
    if not e.reported then e.reported = true; failures = failures + 1; say("FAIL: " .. stage .. ": Lua error: " .. e.msg) end
  end
end

local SW, SH = PG.SW, PG.SH
local SOLD = { kind = "sold", name = "Stranglekelp", count = 7,
  detail = U.Coins(275) .. " · mail in ~1h" }
local LONG = { kind = "undercut", name = "Cenarion Hold Dragonscale Leggings of the Whale of the Long Night",
  detail = "Your auction was undercut by a very long explanation that has to wrap onto a second line of the card" }
local WON = { kind = "won", name = "Silk Cloth", count = 20, detail = "In your mailbox" }

local function closeAll() for i = #AC.Shown(), 1, -1 do AC.Close(AC.Shown()[i]) end end
local function show(...)
  PG.mouseMove(2, 2)
  for _, c in ipairs({ ... }) do AC.Show(c) end
  tick(0.5)
end

-- the top, left and so on of everything a card draws must lie in the card
local function textInside(c, what)
  for _, k in ipairs({ "icon", "title", "detail" }) do
    local l, b, w, h = c[k]:GetRect()
    local cl, cb, cw, ch = c:GetRect()
    check(l >= cl - 0.5 and l + w <= cl + cw + 0.5 and b >= cb - 0.5 and b + h <= cb + ch + 0.5, what .. ": the " .. k .. " is inside the card")
  end
  check(c.title:GetStringHeight() <= c.title:GetHeight() + 1, what .. ": the title is not cut")
  check(c.detail:GetStringHeight() <= c.detail:GetHeight() + 1, what .. ": the detail is not cut")
end
local function onScreen(what)
  for i, c in ipairs(AC.Shown()) do
    check(c:GetLeft() >= -0.5 and c:GetRight() <= SW + 0.5 and c:GetBottom() >= -0.5 and c:GetTop() <= SH + 0.5,
      what .. ": card " .. i .. " is on the screen")
    textInside(c, what .. " card " .. i)
  end
end

-- drag the first card by the real mouse path until the cursor is at (x, y), WoW coordinates (y up), possibly off screen
local function dragTo(x, y)
  local f = AC.Shown()[1]
  local cx, cy = f:GetCenter()
  PG.mouseDown(cx, SH - cy, 1)
  PG.mouseMove(cx + 8, SH - cy + 8)
  PG.mouseMove(x, SH - y)
  PG.mouseUp(x, SH - y, 1)
  tick(0.3)
end

-- ## FAL-607: the first card of a session, before the Ledger window was opened, wears the chosen skin and text size
do
  local st0 = A.UI.Settings()
  local _, base0 = Sk.Fonts.base:GetFont()
  st0.skin, st0.textSize = "terminal", "large"
  Sk.activated = nil -- as at login: nothing has built a view yet
  show(SOLD)
  local k = AC.Shown()[1]
  local _, base1 = Sk.Fonts.base:GetFont()
  local _, ts = k.title:GetFont()
  check(Sk.theme.name == "terminal", "first card: the chosen skin is applied, got " .. tostring(Sk.theme.name))
  check(k.panel.edge.kind == "line" and k.panel.edge.c1 == Sk.theme.plaque.border, "first card: framed in the chosen skin")
  check(base1 > base0 and math.abs(ts - 1.25 * base1) < 0.1, "first card: the chosen text size, got " .. ts .. " over a base of " .. base1)
  closeAll()
  st0.skin, st0.textSize = nil, nil
end

-- ## the size: a quarter over the old card (icon 29, fonts 12 and 10, one detail line 45 high at the default text)
Sk.SetTheme("stone"); Sk.ApplyTextSize(0)
A.UI.Settings().alertPos = nil
show(SOLD)
local f = AC.Shown()[1]
local _, tsize = f.title:GetFont()
local _, dsize = f.detail:GetFont()
local _, bsize = Sk.Fonts.base:GetFont()
local _, ssize = Sk.Fonts.small:GetFont()
check(math.abs(tsize - 1.25 * bsize) < 0.1 and math.abs(dsize - 1.25 * ssize) < 0.1,
  "size: the fonts are 25% larger than the addon's text, got " .. tsize .. " and " .. dsize)
check(f.icon:GetWidth() >= 35 and f.icon:GetWidth() <= 37, "size: the icon is about 25% larger, got " .. f.icon:GetWidth())
check(f:GetHeight() >= 54 and f:GetHeight() <= 57, "size: the card is about 25% taller, got " .. f:GetHeight())
closeAll()

-- a name too long for one line wraps onto a second one instead of being cut
show(LONG)
f = AC.Shown()[1]
check(f.title:GetHeight() > 1.5 * tsize and f.title:GetStringHeight() <= f.title:GetHeight() + 1, "a long item name wraps, got a title " .. f.title:GetHeight() .. " high")
textInside(f, "a long name")
closeAll()

-- ## the frame: the skin's title plaque look (fill, grain, edge), the border inside the card, following a skin change
show(SOLD)
f = AC.Shown()[1]
local function near(a, b) return math.abs(a - b) < 0.5 end
for _, skin in ipairs({ "stone", "blizzard", "classicdark", "terminal", "ellesmere" }) do
  Sk.SetTheme(skin); tick(0.1)
  local p, sp = f.panel, Sk.theme.plaque
  local tip = p.tip and p.tip:IsShown()
  if sp.edge == "tooltip" then
    check(tip, "frame " .. skin .. ": the stock tooltip border")
    if tip then
      local l, b, w, h = p.tip:GetRect()
      local cl, cb, cw, ch = f:GetRect()
      check(near(l, cl) and near(b, cb) and near(w, cw) and near(h, ch), "frame " .. skin .. ": the tooltip border lies on the card's edges")
      local fl, fb, fw, fh = p.bg:GetRect()
      check(near(fl, cl + 3) and near(fb, cb + 3) and near(fw, cw - 6) and near(fh, ch - 6), "frame " .. skin .. ": the fill sits inside the tooltip border")
    end
  else
    check(not tip, "frame " .. skin .. ": no tooltip border")
    local e = p.edge
    if sp.edge == "bevel" then
      check(e.kind == "bevel" and e.c1 == sp.light and e.c2 == sp.dark and e.innerColor == sp.trim, "frame " .. skin .. ": the plaque's bevel and trim")
    else
      check(e.kind == "line" and e.c1 == sp.border, "frame " .. skin .. ": the plaque's line")
    end
    local fl, fb, fw, fh = p.bg:GetRect()
    local cl, cb, cw, ch = f:GetRect()
    check(near(fl, cl) and near(fb, cb) and near(fw, cw) and near(fh, ch), "frame " .. skin .. ": the fill covers the card")
  end
  check(p.tile:IsShown() == (sp.tex ~= nil), "frame " .. skin .. ": the plaque's grain only where the skin has one")
  check(f.title:GetText():find(Sk.Hex(Sk.C.green), 1, true) ~= nil, "frame " .. skin .. ": the title's Sold: takes the skin's green")
  textInside(f, "frame " .. skin)
end
Sk.SetTheme("stone"); tick(0.1)
closeAll()

-- ## flush at every corner: a drop far past a corner keeps the box against both edges, every card centred on the stack
local function centreX(k) return (k:GetLeft() + k:GetRight()) / 2 end
local corners = {
  { "top left", 0, SH, "left", "top" }, { "top right", SW, SH, "right", "top" },
  { "bottom left", 0, 0, "left", "bottom" }, { "bottom right", SW, 0, "right", "bottom" },
}
for _, c in ipairs(corners) do
  local name, x, y, hx, vy = c[1], c[2], c[3], c[4], c[5]
  A.UI.Settings().alertPos = nil
  show(SOLD)
  dragTo(x + (hx == "left" and -400 or 400), y + (vy == "top" and 400 or -400)) -- far past the corner
  local cards = AC.Shown()
  check(cards[1]:IsShown(), name .. ": a drag does not close the card")
  if hx == "left" then check(math.abs(cards[1]:GetLeft()) < 1, name .. ": flush to the left edge, at " .. cards[1]:GetLeft())
  else check(math.abs(cards[1]:GetRight() - SW) < 1, name .. ": flush to the right edge, at " .. cards[1]:GetRight()) end
  if vy == "top" then check(math.abs(cards[1]:GetTop() - SH) < 1, name .. ": flush to the top edge, at " .. cards[1]:GetTop())
  else check(math.abs(cards[1]:GetBottom()) < 1, name .. ": flush to the bottom edge, at " .. cards[1]:GetBottom()) end
  onScreen(name .. " (one card)")

  -- a later, wider card with a wrapped detail and one more: the stack grows away from the edge it is pinned to
  show(LONG, WON)
  cards = AC.Shown()
  check(#cards == 3, name .. ": three cards, got " .. #cards)
  onScreen(name .. " (stacked)")
  for i, k in ipairs(cards) do
    check(math.abs(centreX(k) - centreX(cards[1])) < 1, name .. ": card " .. i .. " is centred on the stack's line")
  end
  for i = 2, #cards do
    if vy == "top" then check(cards[i]:GetTop() <= cards[i - 1]:GetBottom() + 0.5, name .. ": card " .. i .. " is below card " .. (i - 1))
    else check(cards[i]:GetBottom() >= cards[i - 1]:GetTop() - 0.5, name .. ": card " .. i .. " is above card " .. (i - 1)) end
  end
  closeAll()

  -- the spot is saved: the next card comes up on the same edge
  show(WON)
  cards = AC.Shown()
  if vy == "top" then check(math.abs(cards[1]:GetTop() - SH) < 1, name .. ": the saved spot is flush to the top edge again")
  else check(math.abs(cards[1]:GetBottom()) < 1, name .. ": the saved spot is flush to the bottom edge again") end
  onScreen(name .. " (saved spot)")
  closeAll()
  noErrors(name)
end

-- ## FAL-599: the stack is centred on a saved spot, whatever the width of its cards
local st = A.UI.Settings()
for _, spot in ipairs({ { "top", { point = "TOP", x = -300, y = -120 } }, { "bottom", { point = "BOTTOM", x = 250, y = 80 } } }) do
  st.alertPos = { point = spot[2].point, x = spot[2].x, y = spot[2].y }
  show(SOLD)
  local narrow = AC.Shown()[1]
  local nl, nr, nw = narrow:GetLeft(), narrow:GetRight(), narrow:GetWidth()
  check(math.abs((nl + nr) / 2 - (SW / 2 + spot[2].x)) < 1, spot[1] .. ": a narrow card is centred on the saved x, at " .. (nl + nr) / 2)
  closeAll()
  show(LONG)
  local wide = AC.Shown()[1]
  check(wide:GetWidth() > nw + 40, spot[1] .. ": the long card is wider")
  local wl, wr = wide:GetLeft(), wide:GetRight()
  check(math.abs((nl - wl) - (wr - nr)) < 1, spot[1] .. ": growth on both sides is equal, left " .. (nl - wl) .. " right " .. (wr - nr))
  show(SOLD)
  local cs = AC.Shown()
  check(math.abs(centreX(cs[1]) - centreX(cs[2])) < 1, spot[1] .. ": narrow and wide cards of one stack share a centre")
  check(st.alertPos.x == spot[2].x, spot[1] .. ": the saved centre is not changed by the card width")
  closeAll()
end

-- near either side edge a wide card shifts inward just enough and the saved centre stays
show(SOLD)
local narrowW = AC.Shown()[1]:GetWidth()
closeAll()
for _, x in ipairs({ -(SW / 2 - narrowW / 2 - 10), SW / 2 - narrowW / 2 - 10 }) do
  st.alertPos = { point = "TOP", x = x, y = -50 }
  show(LONG, SOLD)
  onScreen("a spot at x " .. x)
  local wide = AC.Shown()[1]
  check(wide:GetLeft() < 0.5 or wide:GetRight() > SW - 0.5, "a spot at x " .. x .. ": the wide card is pushed against the edge")
  check(st.alertPos.x == x, "a spot at x " .. x .. ": the saved centre is kept")
  closeAll()
  show(SOLD)
  check(math.abs(centreX(AC.Shown()[1]) - (SW / 2 + x)) < 1, "a spot at x " .. x .. ": a narrow card is centred on it again")
  closeAll()
end

-- an old corner spot converts once and stays near where it was
st.alertPos = { point = "TOPLEFT", x = 100, y = -200 }
show(SOLD)
local oldCard = AC.Shown()[1]
check(st.alertPos.point == "TOP" and st.alertPos.y == -200, "an old top left spot is saved in the new form, kept on the top edge")
check(math.abs(oldCard:GetLeft() - 100) < 1, "an old top left spot: the card's left edge stays where it was, at " .. oldCard:GetLeft())
closeAll()
st.alertPos = { point = "BOTTOMRIGHT", x = -60, y = 40 }
show(SOLD)
oldCard = AC.Shown()[1]
check(st.alertPos.point == "BOTTOM" and st.alertPos.y == 40, "an old bottom right spot is saved in the new form, kept on the bottom edge")
check(math.abs(oldCard:GetRight() - (SW - 60)) < 1, "an old bottom right spot: the card's right edge stays where it was, at " .. oldCard:GetRight())
local converted = st.alertPos.x
closeAll(); show(LONG)
check(st.alertPos.x == converted, "an old spot is converted once")
closeAll()
st.alertPos = nil
show(SOLD)
check(math.abs(centreX(AC.Shown()[1]) - SW / 2) < 1 and AC.Shown()[1]:GetTop() > SH - 400, "no spot: centred at the top")
closeAll()

-- a drag saves the centre where it was dropped and the nearer top or bottom edge, and the next stack comes up there
for _, drop in ipairs({ { "upper", SW * 0.3, SH * 0.8 }, { "lower", SW * 0.7, SH * 0.2 } }) do
  st.alertPos = nil
  show(SOLD)
  dragTo(drop[2], drop[3])
  local k = AC.Shown()[1]
  local up = drop[1] == "upper"
  local cx0, cy0 = centreX(k), up and k:GetTop() or k:GetBottom()
  check(st.alertPos.point == (drop[1] == "upper" and "TOP" or "BOTTOM"), drop[1] .. " drop: the nearer edge is saved, got " .. tostring(st.alertPos.point))
  check(math.abs(st.alertPos.x - (cx0 - SW / 2)) < 1.5, drop[1] .. " drop: the box's centre is saved, got " .. st.alertPos.x)
  closeAll(); show(LONG)
  check(math.abs(centreX(AC.Shown()[1]) - cx0) < 1 and math.abs((up and AC.Shown()[1]:GetTop() or AC.Shown()[1]:GetBottom()) - cy0) < 1,
    drop[1] .. " drop: a wider card comes up on the same centre and edge, " .. centreX(AC.Shown()[1]) .. " vs " .. cx0 .. ", " )
  closeAll()
end

-- top and bottom stacking: away from the edge, the newest last
st.alertPos = { point = "TOP", x = 0, y = -100 }
show(SOLD, WON, SOLD)
local stack = AC.Shown()
check(math.abs(stack[1]:GetTop() - (SH - 100)) < 1 and stack[2]:GetTop() <= stack[1]:GetBottom() + 0.5
  and stack[3]:GetTop() <= stack[2]:GetBottom() + 0.5, "a top spot stacks down from the edge")
closeAll()
st.alertPos = { point = "BOTTOM", x = 0, y = 100 }
show(SOLD, WON, SOLD)
stack = AC.Shown()
check(math.abs(stack[1]:GetBottom() - 100) < 1 and stack[2]:GetBottom() >= stack[1]:GetTop() - 0.5
  and stack[3]:GetBottom() >= stack[2]:GetTop() - 0.5, "a bottom spot stacks up from the edge")
closeAll()

-- ## a spot saved by an earlier version (the top left corner of the stack, x and y only) near the right and bottom edges
-- must not let a wide card run off the screen
st.alertPos = { x = SW - 100, y = -(SH - 20) }
show(SOLD, LONG)
onScreen("a spot saved near the bottom right")
closeAll()

-- the spot is kept when the screen is the same size again: a drag to the middle saves a plain place, not the edge
st.alertPos = nil
show(SOLD)
local mid = AC.Shown()[1]
dragTo(SW / 2, SH / 2)
local l0, t0 = AC.Shown()[1]:GetLeft(), AC.Shown()[1]:GetTop()
closeAll(); show(SOLD)
check(math.abs(AC.Shown()[1]:GetLeft() - l0) < 1 and math.abs(AC.Shown()[1]:GetTop() - t0) < 1, "a spot in the middle of the screen is kept")
onScreen("the middle")
closeAll()
AC.ResetPosition()
check(st.alertPos == nil, "reset forgets the spot")

-- ## a card that expires or is closed while another one is dragged must not end that drag or put the stack back
st.alertPos = nil
show(SOLD, WON)
local dragged = AC.Shown()[2]
local cx, cy = dragged:GetCenter()
PG.mouseDown(cx, SH - cy, 1)
PG.mouseMove(cx + 8, SH - cy + 8)
PG.mouseMove(cx + 60, SH - cy + 60)
AC.Close(AC.Shown()[1])
check(AC.Shown()[1] == dragged and #AC.Shown() == 1, "the other card is closed, the dragged one stays")
local midLeft = dragged:GetLeft()
PG.mouseMove(cx + 160, SH - cy + 160)
check(math.abs(dragged:GetLeft() - (midLeft + 100)) < 1, "the drag goes on after another card closed")
PG.mouseUp(cx + 160, SH - cy + 160, 1)
tick(0.3)
check(type(st.alertPos) == "table", "the drop is saved")
check(math.abs(dragged:GetLeft() - (midLeft + 100)) < 10, "the stack stays where it was dropped, not at the old spot")
onScreen("a card closed mid drag")
closeAll()
-- the dragged card itself going away ends the drag where it is
st.alertPos = nil
show(SOLD)
dragged = AC.Shown()[1]
cx, cy = dragged:GetCenter()
PG.mouseDown(cx, SH - cy, 1)
PG.mouseMove(cx + 8, SH - cy + 8)
PG.mouseMove(cx + 90, SH - cy + 90)
local gone = dragged:GetLeft()
AC.Close(dragged)
PG.mouseUp(cx + 90, SH - cy + 90, 1)
tick(0.3)
check(type(st.alertPos) == "table", "the drop is saved when the dragged card closed")
show(SOLD)
check(math.abs(AC.Shown()[1]:GetLeft() - gone) < 1.5, "the next card appears where the dragged one was dropped")
closeAll()

-- ## a saved spot that is not a table of numbers is no spot
for _, bad in ipairs({ "left", 5, true, { point = "TOPLEFT", x = "7", y = 0 }, { x = 3 }, { x = 0, y = {} } }) do
  st.alertPos = bad
  show(SOLD)
  check(math.abs(AC.Shown()[1]:GetTop() - (SH - 190)) < 1 or AC.Shown()[1]:GetTop() > SH - 400, "a saved spot " .. type(bad) .. " is read as unset")
  closeAll()
end

-- ## a hovered stack that holds a gap still fits its box, so the top card does not poke over the screen's edge
st.alertPos = { point = "BOTTOM", x = 0, y = SH }
show(SOLD, WON, SOLD)
local top = AC.Shown()[3]
local hx, hy = top:GetCenter()
PG.mouseMove(hx, SH - hy)
AC.Close(AC.Shown()[1])
AC.Show(LONG)
onScreen("a hovered stack with a gap")
PG.mouseMove(2, 2)
tick(0.5)
closeAll()
st.alertPos = nil
noErrors("alert card")

if failures > 0 then say(failures .. " alert card check(s) failed"); os.exit(1) end
say("alert card: all checks passed")
