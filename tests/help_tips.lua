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
local A = FAL
local S = A.UI.Skin
local T = S.TIP
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1; say("FAIL: " .. msg) end end
local function plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function near(a, b) return math.abs(a - b) < 0.01 end
local function tick(n) for _ = 1, math.max(1, math.floor(n * 4)) do PG.tick(0.25) end end
local function colourOf(l, c) return near(l.r, c[1]) and near(l.g, c[2]) and near(l.b, c[3]) end

local owner = CreateFrame("Frame", nil, UIParent)
owner:SetSize(20, 20); owner:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
local function draw(spec)
  local tip = S.Tip(owner, "ANCHOR_RIGHT")
  tip:Help(spec)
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
spec.status = { "Scan is running." }
local pt = S.HelpPlain(spec)
spec.status = nil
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
local function withStatus(status)
  local s = {}
  for k, v in pairs(spec) do s[k] = v end
  s.status = status
  return s
end
lines = draw(withStatus({ "Scan is running." }))
check(plain(lines[2].text) == "Scan is running." and colourOf(lines[2], T.orange), "status sits under the title in orange")
lines = draw(withStatus({}))
check(not find(lines, "Scan is running"), "an empty status list draws nothing")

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
-- smart quotes and brackets: a line never starts with a closing mark or ends with an opening one
local quoted = "两者都会在你输入时缩小“推荐”。" .. string.rep("按“回报”排序（利润），再看「价格」《书》【表】。", 8) .. "‘引’"
local closers = { "”", "’", "）", "」", "》", "】", "。", "，", "：", "！", "？", "、" }
local openers = { "“", "‘", "（", "「", "《", "【" }
for _, width in ipairs({ 30, 45, 70, S.HELP_WIDTH }) do
  local wrapped = S.HelpWrap(quoted, width, "")
  check(#wrapped > 1, "a quoted zhCN text wraps at " .. width .. " px")
  for _, l in ipairs(wrapped) do
    for _, m in ipairs(closers) do check(l:sub(1, #m) ~= m, "a closing mark starts a line at " .. width .. " px: " .. l) end
    for _, m in ipairs(openers) do check(l:sub(-#m) ~= m, "an opening mark ends a line at " .. width .. " px: " .. l) end
  end
  check(table.concat(wrapped) == quoted, "quoted zhCN wrap at " .. width .. " px keeps every character")
end
local latin = S.HelpWrap("Show \226\128\156risky\226\128\157 lists the low-trust ones.", 1000, "")
check(#latin == 1 and latin[1] == "Show \226\128\156risky\226\128\157 lists the low-trust ones.", "smart quotes in Latin text keep their spaces")

-- a term row: "Term: text" in Latin, "术语：text" when the term ends in a CJK character
local tl = draw({ sections = { { rows = { { term = "回报", text = "净额除以成本" }, { term = "Return", text = "net / cost" } } } } })
local cjkRow, latinRow = find(tl, "回报"), find(tl, "Return")
check(cjkRow and plain(cjkRow.text) == "回报：净额除以成本", "a CJK term takes a full-width colon and no space, got " .. tostring(cjkRow and plain(cjkRow.text)))
check(latinRow and plain(latinRow.text) == "Return: net / cost", "a Latin term keeps ': '")
check(S.HelpPlain({ sections = { { rows = { { term = "回报", text = "x" } } } } }) == "回报：x", "HelpPlain follows the same separator")

-- the button tint shows in every button style (the Classic style's stock label is gold: the untinted one is quieter)
local function lab(b) return { b.fs:GetTextColor() } end
local function same(a, c) return near(a[1], c[1]) and near(a[2], c[2]) and near(a[3], c[3]) end
local seen = {}
for _, skin in ipairs(A.DB.SKIN_KEYS) do
  S.SetTheme(skin); tick(0.3)
  local b = S.Button(owner, "(?)", 30, nil, function() end)
  b:SetTint(nil, "muted"); tick(0.1)
  local plainCol = lab(b)
  b:SetTint("gold", "muted"); tick(0.1)
  local tinted = lab(b)
  check(same(tinted, S.C.gold), skin .. " (" .. b.mode .. "): a tinted button has the gold label")
  check(not same(plainCol, tinted), skin .. " (" .. b.mode .. "): the tint changes the label, plain " .. table.concat(plainCol, ","))
  if b.mode == "native" then check(same(plainCol, S.C.muted), skin .. ": an untinted native button has the quiet label") end
  b:SetTint(nil, nil); tick(0.1)
  check(not same(lab(b), tinted) or b.mode == "native" and same(lab(b), S.C.gold), skin .. " (" .. b.mode .. "): SetTint(nil) takes the gold off")
  seen[b.mode] = true
end
S.SetTheme("stone")
check(seen.raised and seen.flat and seen.native, "every button style was tried: raised " .. tostring(seen.raised) .. ", flat " .. tostring(seen.flat) .. ", native " .. tostring(seen.native))
local over = S.HelpWrap("short " .. string.rep("x", 200), 100, "")
check(#over == 2 and over[1] == "short", "a word wider than the width gets its own line")

-- An addon tooltip sits on a solid fill, so the list under it never shows through (FAL-613); the next tooltip of the
-- game or another addon (its own SetOwner) drops the fill and keeps the client's look.
do
  draw({ title = "Plan" })
  local back = S.tipBacking
  check(back and back:IsShown(), "an addon tooltip has its solid fill")
  check(back and back._color and back._color[4] == 1, "the fill is opaque")
  GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
  check(back and not back:IsShown(), "another tooltip's SetOwner drops the fill")
  draw({ title = "Plan" })
  check(back and back:IsShown(), "the next addon tooltip has the fill again")
  GameTooltip:Hide()
end

if failures > 0 then os.exit(1) end
say("help_tips: ok")
