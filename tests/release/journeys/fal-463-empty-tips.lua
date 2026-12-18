-- Empty lists offer a way back and tooltip hints read the same way (FAL-463, FAL-465): an emptied Activity list shows an
-- icon, what is missing, why, and a Show all button that clears the filters hiding the rows; a tooltip's hint reads
-- "<Key> action", dim, last, after one blank line.
local function plain(P, s) return (P.Ids.plain(s or "")) end

-- The rows a list shows (its clickable rows that carry data).
local function listRows(P, list)
  local n = 0
  for _, c in ipairs(P.all({ within = list.frame })) do if c.f.data ~= nil then n = n + 1 end end
  return n
end

-- The tooltip's lines after a hover: { text (plain), raw, r, g, b }.
local function lines(P)
  local out = {}
  for _, l in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = { text = plain(P, l.text), raw = l.text, r = l.r, g = l.g, b = l.b }
  end
  return out
end

local function dim(P, l)
  local d = P.A.UI.Skin.TIP.dim
  return math.abs(l.r - d[1]) + math.abs(l.g - d[2]) + math.abs(l.b - d[3]) < 0.01
end

-- Hover `target`, find the hint line starting with `key`: it is the last line, dim, in a gold key plus its action,
-- after one blank line, and no colon follows the key.
local function hint(P, target, key, action, where)
  P.hover(target)
  local ls = lines(P)
  local last = ls[#ls]
  P.expect(last and last.text == key .. " " .. action, where .. ": the hint reads '" .. key .. " " .. action .. "'", last and last.text)
  P.expect(last and last.raw:find("^|cffffd100" .. key .. "|r "), where .. ": the key is gold", last and last.raw)
  P.expect(last and dim(P, last), where .. ": the hint is the dim colour")
  local blank, at = 0, nil
  for i, l in ipairs(ls) do if l.text == "" then blank = blank + 1; at = i end end
  P.eq(blank, 1, where .. ": one blank line sets the hints apart")
  P.eq(at, #ls - 1, where .. ": and it comes right before the hint")
  P.expect(not (last and last.text:find(key .. ":", 1, true)), where .. ": no colon after the key")
  P.unhover()
end

return {
  name = "fal-463-empty-tips",
  title = "A player empties Activity with filters, gets an explained empty list with Show all, and reads one tooltip hint style",
  covers = { "fal-463-empty-tips" },
  features = { "Activity", "How it works" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local char = A.Util.Char()

    P.step("filter the AH feed down to nothing: the empty list says what is missing and why")
    P.open("activity")
    local ap = view.pages.activity
    local before = listRows(P, ap.feed)
    P.expect(before > 0, "the feed has rows to start with", tostring(before))
    P.choose(view.filters, char)
    P.choose(view.rangeDrop, "Today")
    P.type(ap.searchBox.edit, "NoSuchAuctionFixture")
    local e = ap.feed.empty
    P.expect(e.line:IsVisible() and e.glyph:IsShown(), "an icon shows over the empty list")
    P.eq(e.line:GetText(), "No activity for this filter", "the line says what is missing")
    P.expect(e.reason:IsShown(), "and a reason is given")
    local reason = e.reason:GetText() or ""
    P.expect(reason:find(char, 1, true) and reason:find("NoSuchAuctionFixture", 1, true) and reason:find("Range: today", 1, true),
      "the reason names the character, the search and the range", reason)
    P.see("Show all")
    P.look("empty Activity with Show all")
    P.click({ text = "Show all" })
    P.eq(A.UI.state.char, nil, "Show all clears the character")
    P.eq(ap.searchBox:GetText(), "", "and the search")
    P.eq(A.UI.Range(), "all", "and puts the range back to all time")
    P.expect(not e.line:IsVisible(), "the empty list goes away")
    P.notSee("No activity for this filter")
    P.eq(listRows(P, ap.feed), before, "and the rows are back")

    P.step("hide every type in Other activity: its empty list offers Show all too")
    P.click(ap.viewButtons.other)
    local rows0 = #ap.other:Rows()
    P.expect(rows0 > 0, "the Other view has rows to start with", tostring(rows0))
    for _, chip in pairs(ap.other.chips) do if chip.selected then P.click(chip) end end
    local oe = ap.other.list.empty
    P.eq(#ap.other:Rows(), 0, "no chips on: no rows")
    P.expect(oe.line:IsVisible() and oe.glyph:IsShown(), "an icon shows over the empty Other list")
    P.eq(oe.line:GetText(), "No other activity for this filter", "the line says what is missing")
    P.expect(oe.reason:IsShown(), "and a reason is given")
    P.click({ text = "Show all" })
    P.expect(#ap.other:Rows() > 0 and not oe.line:IsVisible(), "Show all brings the Other rows back")
    for k, on in pairs(ap.other.kinds) do P.expect(on == true, "Show all turns the " .. k .. " chip back on") end

    P.step("tooltip hints: the key first, then what it does, dim, after a blank line")
    P.open("ledger")
    local page = view.pages.ledger
    hint(P, page.recentRows[1], "Click", "open it in Activity", "a recent row")
    hint(P, page.sourceRows[1], "Click", "open Stats > Gold flow", "a Where gold came from row")
  end,
}
