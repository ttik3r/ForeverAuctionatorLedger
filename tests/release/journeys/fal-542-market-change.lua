-- Market's list has one flat Change column (the price change over the range: + green, - red) where it had vs Market and
-- Trend, and its headers show in full: a column that does not fit is left out, never cut ("TREN..."), and each header says
-- what its column means when the player hovers it.

local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

return {
  name = "fal-542-market-change",
  title = "A player reads Market's Change column and its headers at the smallest window and the largest text",
  covers = { "fal-542-market-change" },
  features = { "How it works" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local S = A.UI.Skin
    P.step("the player opens Market")
    P.open("market")
    local mv = P.view().pages.market
    local hdr = mv.results.header.buttons
    P.expect(hdr.vs == nil, "Market has no vs Market column any more")
    P.expect(hdr.change ~= nil, "Market has a Change column")

    local function headers(where)
      local shown = 0
      for key, b in pairs(hdr) do
        if b:IsVisible() then
          shown = shown + 1
          local texts = { b.fs:GetText() or "", b.chip and b.chip:GetText() or "" }
          P.expect(not (texts[1] .. texts[2]):find("\n", 1, true), where .. ": the " .. key .. " header is one text over two lines, which the client cuts short")
          P.expect(b.fs:GetStringWidth() <= b:GetWidth() - 14 + 0.5, where .. ": the " .. key .. " header " .. texts[1] .. " is cut off")
          P.expect(not b.chip or b.chip:GetStringWidth() <= b:GetWidth() - 14 + 0.5, where .. ": the " .. key .. " header range " .. texts[2] .. " is cut off")
        end
      end
      P.expect(shown >= 4, where .. ": the list keeps its main columns, " .. shown .. " shown")
      P.expect(hdr.change:IsVisible(), where .. ": the Change column is shown")
      P.eq(plain(hdr.change.fs:GetText()), A.L["Change"]:upper(), where .. ": the Change header")
    end

    P.step("the headers at the default window, the smallest window and the largest text")
    headers("default")
    P.size(840, 498)
    headers("smallest window")
    P.textSize("largest")
    headers("largest text")
    P.look("Market headers at the smallest window and the largest text")
    P.textSize("normal")

    P.step("the player hovers the Change header")
    local tip = P.hover(hdr.change)
    P.expect(tip:find(A.L["Price change over the range: green up, red down"], 1, true), "the Change header says what it means", tip)
    P.unhover()

    P.step("a rising price reads + in green and a falling one - in red")
    local up, down
    for _, r in ipairs(mv.results.rows or {}) do
      local pct = r.kind == "item" and r.change and r.change.pct
      if pct and pct > 0.05 and not up then up = r end
      if pct and pct < -0.05 and not down then down = r end
    end
    P.expect(up or down, "the watchlist has an item that moved")
    local function cell(r)
      local found
      mv.results.scrollBox:ForEachFrame(function(row) if row.data == r then found = row end end)
      return found and found.change:GetText() or ""
    end
    if up then
      local txt = cell(up)
      P.expect(txt:find("^|c" .. S.Hex(S.C.green)) and plain(txt):sub(1, 1) == "+", "a rising price reads + in green: " .. txt)
    end
    if down then
      local txt = cell(down)
      P.expect(txt:find("^|c" .. S.Hex(S.C.red)) and plain(txt):sub(1, 1) == "-", "a falling price reads - in red: " .. txt)
    end
  end,
}
