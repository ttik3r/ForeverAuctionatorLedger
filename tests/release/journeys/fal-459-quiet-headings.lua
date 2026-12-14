-- The Ledger's panels breathe and its headings go quiet (FAL-459, FAL-460): sentence-case panel titles and KPI captions
-- with the range in a muted chip, column heads in capitals, a dim dash for a value not known yet, 8 px between tiles and
-- panels, 21 px panel rows (20 on Terminal), a first row a fixed head under the title, a bar behind each source as wide
-- as the source is large, and "All activity >" in the accent colour. Checked on every skin.
local function colour(fs, c)
  local r, g, b = fs:GetTextColor()
  return r and c and math.abs(r - c[1]) + math.abs(g - c[2]) + math.abs(b - c[3]) < 0.01
end

local function walk(f, fn)
  fn(f)
  for _, c in ipairs({ f:GetChildren() }) do walk(c, fn) end
end

return {
  name = "fal-459-quiet-headings",
  title = "A player opens the Ledger on every skin and its titles, captions, spacing, rows, source bars and links follow the quiet heading rules",
  covers = { "fal-459-quiet-headings" },
  features = { "How it works" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local page = P.view().pages.ledger
    for _, skin in ipairs(A.UI.Themes.order) do
      P.step(skin .. ": titles and captions")
      P.skin(skin)
      P.open("ledger")
      P.click(page.layoutButtons.simple)
      local S = A.UI.Skin
      local C = S.C

      for i, name in ipairs({ "Net worth", "Profit curve", "Where gold came from" }) do
        local ti = page.panels[i].title
        local text = ti:GetText() or ""
        P.eq(text, name, skin .. ": panel " .. i .. " is titled in sentence case")
        P.expect(text ~= text:upper(), skin .. ": the title is not capitals", text)
        P.expect(colour(ti, C.label),
          skin .. ": the title is the label colour, not gold")
        if i > 1 then
          P.expect((ti.chip:GetText() or ""):find("^ · "), skin .. ": the range sits in a chip after the title", ti.chip:GetText())
          P.expect(colour(ti.chip, C.muted),
            skin .. ": the range chip is muted")
        end
      end
      local captions = 0
      for _, t in ipairs(page.tiles) do
        local cap = t.label:GetText() or ""
        captions = captions + 1
        P.expect(cap ~= cap:upper(), skin .. ": the KPI caption is sentence case", cap)
        P.expect(colour(t.label, C.muted),
          skin .. ": the KPI caption is muted", cap)
      end
      P.expect(page.tiles[2].label:GetText():find("^Net"), skin .. ": the second tile is captioned Net", page.tiles[2].label:GetText())
      P.eq(P.Ids.plain(page.sourceTotal.label:GetText()), "Total", skin .. ": the totals row reads Total")

      P.step(skin .. ": column heads, dim dashes and the link")
      local head, dashes, questions = nil, 0, 0
      walk(page.panels[1], function(f)
        if f.cells then
          for _, cell in ipairs(f.cells) do
            local tx = cell:GetText() or ""
            if tx:find(A.UI.UNKNOWN, 1, true) then
              dashes = dashes + 1
              P.expect(tx:find("|c" .. S.Hex(C.dim), 1, true), skin .. ": an unknown value is dim", tx)
            end
            if tx:find("?", 1, true) then questions = questions + 1 end
          end
          if f:GetHeight() < 20 and f:IsVisible() then head = head or f end
        end
      end)
      P.expect(dashes > 0 and questions == 0, skin .. ": unknown net worth parts show a dim dash, never a question mark", dashes .. "/" .. questions)
      P.expect(head and head.cells[2]:GetText() == P.Ids.plain(head.cells[2]:GetText()):upper(), skin .. ": the net worth column heads stay capitals")
      local more = page.allActivity
      P.expect(colour(more.fs, C.accent),
        skin .. ": All activity > is the accent colour")
      P.hover(more)
      P.expect(colour(more.fs, C.num),
        skin .. ": hovering it brightens it")
      P.unhover()
      P.expect(colour(more.fs, C.accent),
        skin .. ": and it returns to the accent")

      P.step(skin .. ": spacing, row height and the head under each title")
      P.eq(S.Space.s, 8, skin .. ": the spacing scale has an 8 step")
      local t1, t2, t3 = page.tiles[1], page.tiles[2], page.tiles[3]
      P.eq(t2:GetLeft() - t1:GetRight(), 8, skin .. ": tiles sit 8 px apart")
      P.eq(t3:GetLeft() - t2:GetRight(), 8, skin .. ": the next tile too")
      P.eq(page.panels[2]:GetLeft() - page.panels[1]:GetRight(), 8, skin .. ": panels sit 8 px apart")
      P.eq(page.panels[3]:GetLeft() - page.panels[2]:GetRight(), 8, skin .. ": the next panel too")
      P.eq(t1:GetBottom() - page.panels[1]:GetTop(), 8, skin .. ": tiles sit 8 px over the panels")
      local want = S.PanelRowH()
      P.eq(want, (skin == "terminal" or skin == "ellesmere") and 20 or 21, skin .. ": the panel row height of the skin")
      P.eq(page.recentRows[1]:GetHeight(), want, skin .. ": a recent activity row is the panel row height")
      P.eq(page.sourceRows[1]:GetHeight(), want, skin .. ": and a source row")
      P.eq(page.recent:GetTop() - page.recentRows[1]:GetTop(), S.HeadH(), skin .. ": the first recent row starts a fixed head under the title")
      P.eq(page.panels[3]:GetTop() - page.sourceRows[1]:GetTop(), S.HeadH() + want, skin .. ": the first source row sits under the column heads")

      P.step(skin .. ": a bar behind each source, as wide as the source is large")
      local rows = {}
      for _, r in ipairs(page.sourceRows) do
        if r:IsVisible() and r.d and r.d.color and not r.d.excluded then rows[#rows + 1] = r end
      end
      P.expect(#rows >= 2, skin .. ": two sources have a bar", tostring(#rows))
      local wider = false
      for _, a in ipairs(rows) do
        P.expect(a.catBar:IsShown() and a.catEdge:GetWidth() == 2 and a.catBar:GetWidth() >= 4, skin .. ": " .. a.d.label .. " has its bar and 2 px edge")
        for _, b in ipairs(rows) do
          if math.max(a.d.inn, a.d.out) > math.max(b.d.inn, b.d.out) then
            P.expect(a.catBar:GetWidth() >= b.catBar:GetWidth(), skin .. ": " .. a.d.label .. " is not narrower than " .. b.d.label)
            wider = wider or a.catBar:GetWidth() > b.catBar:GetWidth()
          end
        end
      end
      P.expect(wider, skin .. ": a bigger source gets a wider bar")
      P.expect(not page.sourceTotal.catBar:IsShown(), skin .. ": the total row has no bar")
      P.look(skin .. " Ledger")
    end
    P.skin("stone")
  end,
}
