-- The sale, won and undercut cards sit flush against any screen edge or corner with all their text inside, grow away from
-- the edge they are pinned to, wear an even theme border and are a quarter larger than before (FAL-485, reported by
-- ttik3r: the card stopped short of the right edge and its text ran off the screen).
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local say = print
dofile("playground/wow/load.lua")
local PG = PG
PG.boot({ seed = 1 })
local A = AHLedger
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
  detail = U.Coins(275) .. ", in your mailbox in about an hour" }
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

-- ## the border: even on all four sides and the theme's own, in every skin, following a skin change
show(SOLD)
f = AC.Shown()[1]
for _, skin in ipairs({ "stone", "blizzard", "classicdark", "terminal", "ellesmere" }) do
  Sk.SetTheme(skin); tick(0.1)
  local e = f.panel.edge
  check(e.kind == "line" and e.c1 == Sk.C.border and e.c2 == nil, "border " .. skin .. ": an even line of the theme's border colour")
end
Sk.SetTheme("stone"); tick(0.1)
closeAll()

-- ## flush at every corner: the cards stay on the screen, touch the edge they are pinned to and keep all text inside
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
  local widest = 0
  for _, k in ipairs(cards) do widest = math.max(widest, k:GetWidth()) end
  for i, k in ipairs(cards) do
    if hx == "left" then check(math.abs(k:GetLeft()) < 1, name .. ": card " .. i .. " aligned to the left edge, at " .. k:GetLeft())
    else check(math.abs(k:GetRight() - SW) < 1, name .. ": card " .. i .. " aligned to the right edge, at " .. k:GetRight()) end
  end
  for i = 2, #cards do
    if vy == "top" then check(cards[i]:GetTop() <= cards[i - 1]:GetBottom() + 0.5, name .. ": card " .. i .. " is below card " .. (i - 1))
    else check(cards[i]:GetBottom() >= cards[i - 1]:GetTop() - 0.5, name .. ": card " .. i .. " is above card " .. (i - 1)) end
  end
  closeAll()

  -- the spot is saved: the next card comes up there
  show(WON)
  cards = AC.Shown()
  if hx == "left" then check(math.abs(cards[1]:GetLeft()) < 1, name .. ": the saved spot is flush to the left edge again")
  else check(math.abs(cards[1]:GetRight() - SW) < 1, name .. ": the saved spot is flush to the right edge again") end
  if vy == "top" then check(math.abs(cards[1]:GetTop() - SH) < 1, name .. ": the saved spot is flush to the top edge again")
  else check(math.abs(cards[1]:GetBottom()) < 1, name .. ": the saved spot is flush to the bottom edge again") end
  closeAll()
  noErrors(name)
end

-- ## a spot saved by an earlier version (the top left corner of the stack, x and y only) near the right and bottom edges
-- must not let a wide card run off the screen
local st = A.UI.Settings()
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
noErrors("alert card")

if failures > 0 then say(failures .. " alert card check(s) failed"); os.exit(1) end
say("alert card: all checks passed")
