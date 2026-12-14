-- The (?) help tooltips are structured (FAL-487): a gold title, an orange status only while there is one, coloured headings,
-- a gold "Term:" on each term row, formulas in their own colour, a dim foot, and no line wider than S.HELP_WIDTH, in English and CJK.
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
local S = A.UI.Skin
local T = S.TIP
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1; say("FAIL: " .. msg) end end
local function plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function near(a, b) return math.abs(a - b) < 0.01 end
local function colourOf(l, c) return near(l.r, c[1]) and near(l.g, c[2]) and near(l.b, c[3]) end

local owner = CreateFrame("Frame", nil, UIParent)
owner:SetSize(20, 20); owner:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
local function draw(spec, status)
  local tip = S.Tip(owner, "ANCHOR_RIGHT")
  tip:Help(spec, status)
  tip:Show()
  return GameTooltip._lines
end
local function find(lines, text)
  for i, l in ipairs(lines) do if plain(l.text):find(text, 1, true) then return l, i end end
end

local spec = {
  title = "Plan",
  intro = "Buys, crafts and sells, best return per gold first.",
  sections = {
    { heading = "How it is ranked", rows = {
      { formula = "Net = chance x (profit + cost) - cost - (1 - chance) x deposit x reposts and a long tail to wrap around" },
      { term = "Return", text = "net / cost" },
      { key = "shift", text = "add to a shopping list" },
      "A plain row" } },
    { heading = "Empty", rows = {} },
  },
  foot = "Suggestions only.",
}

-- plain text keeps one line per row, so a test can read what a player reads
local pt = S.HelpPlain(spec, { "Scan is running." })
check(pt:find("Plan\nScan is running.\nBuys", 1, true), "HelpPlain: title, status, intro in order, got " .. pt)
check(pt:find("Return: net / cost", 1, true), "HelpPlain: a term row reads 'Term: text'")

local lines = draw(spec)
check(colourOf(lines[1], T.gold) and plain(lines[1].text) == "Plan", "the title is gold")
local intro = find(lines, "Buys, crafts")
check(intro and colourOf(intro, T.white), "the intro is white")
local head = find(lines, "How it is ranked")
check(head and colourOf(head, T.blue), "a heading is coloured")
check(not find(lines, "Empty"), "a section without rows draws nothing")
local f1 = find(lines, "Net = chance")
check(f1 and colourOf(f1, T.calc), "a formula has its own colour")
local f2 = find(lines, "and a long tail")
check(f2 and colourOf(f2, T.calc) and f2.text:find("^  "), "a wrapped formula line keeps the colour and hangs under the first")
local term = find(lines, "Return:")
check(term and colourOf(term, T.grey) and term.text:find("|c", 1, true), "a term row is grey with the term in a colour code")
check(find(lines, "Shift-click:"), "a key row shows the key's name as its term")
check(colourOf(select(1, find(lines, "Suggestions only")), T.dim), "the foot is dim")
check(not find(lines, "Scan is running"), "no status line when there is none")
local blanks = 0
for _, l in ipairs(lines) do if l.text == " " then blanks = blanks + 1 end end
check(blanks == 2, "one blank line before the section and one before the foot, got " .. blanks)
for _, l in ipairs(lines) do
  check(S.TipTextWidth(plain(l.text)) <= S.HELP_WIDTH, "line wider than " .. S.HELP_WIDTH .. ": " .. plain(l.text))
end

-- the status comes right under the title, in orange, only with a sentence
lines = draw(spec, { "Scan is running." })
check(plain(lines[2].text) == "Scan is running." and colourOf(lines[2], T.orange), "status sits under the title in orange")
lines = draw(spec, {})
check(not find(lines, "Scan is running"), "an empty status list draws nothing")
lines = draw({ title = "T", status = { "From the spec." }, intro = "x" })
check(colourOf(lines[2], T.orange), "spec.status is drawn as a status")

-- wrapping: words stay whole, a CJK text breaks between characters under the width
local w = S.HelpWrap(string.rep("word ", 80), S.HELP_WIDTH, "")
check(#w > 1, "a long text wraps")
for _, l in ipairs(w) do check(S.TipTextWidth(l) <= S.HELP_WIDTH and not l:find("^ ") and not l:find(" $"), "wrapped line fits and is trimmed: '" .. l .. "'") end
local cjk = S.HelpWrap(string.rep("净额回报利润", 30), S.HELP_WIDTH, "")
check(#cjk > 1, "a CJK text wraps")
for _, l in ipairs(cjk) do check(S.TipTextWidth(l) <= S.HELP_WIDTH, "CJK line fits") end
check(table.concat(cjk) == string.rep("净额回报利润", 30), "CJK wrap keeps every character")
local mark = S.HelpWrap(string.rep("净额", 40) .. "。", S.HELP_WIDTH, "")
check(not mark[#mark]:find("^。"), "a closing mark does not start a line")
-- full-width marks (EF BC xx) stay with the character before them, whatever the width
local zh = "净额，回报：利润！" .. string.rep("每次制造利润，按回报排序：", 12) .. "（括号）"
local marks = { ["，"] = true, ["："] = true, ["！"] = true, ["？"] = true, ["；"] = true, ["）"] = true, ["。"] = true }
for _, width in ipairs({ 40, 70, S.HELP_WIDTH }) do
  local wrapped = S.HelpWrap(zh, width, "")
  check(#wrapped > 1, "a zhCN sentence wraps at " .. width .. " px")
  for _, l in ipairs(wrapped) do
    check(not marks[l:sub(1, 3)], "a full-width mark starts a line at " .. width .. " px: " .. l)
  end
  check(table.concat(wrapped) == zh, "zhCN wrap at " .. width .. " px keeps every character")
end
check(S.HelpWrap("，", 100, "")[1] == "，", "a lone mark is kept")
local over = S.HelpWrap("short " .. string.rep("x", 200), 100, "")
check(#over == 2 and over[1] == "short", "a word wider than the width gets its own line")

if failures > 0 then os.exit(1) end
say("help_tips: ok")
