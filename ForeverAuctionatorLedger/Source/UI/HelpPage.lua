-- Help page: topics on the left (A.Help.TOPICS, Core/Help.lua), their questions and answers on the right, each with
-- an optional button to the place it talks about. Opened by the ? beside the cog, Settings > General and /fal help;
-- /fal new opens it on What's new. Every frame is made once; a text size or skin change only places them again.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local H, SE = A.Help, A.Settings

local LEFT_W, LIST_ROW, PAD = 230, 32, 14
local CONTENT_W = 500 -- the questions and answers column, as in Settings
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- What a link button reads: "Settings > Section[ > Tab]" or "Open Page".
local function linkText(link)
  if link.page then
    for _, p in ipairs(UI.PAGES) do if p.key == link.page then return L["Open %s"]:format(p.label) end end
    return L["Open %s"]:format(link.page)
  end
  local where = link.settings
  for _, d in ipairs(SE.SECTIONS) do if d.key == link.settings then where = d.label end end
  if link.settings == "goblinomics" and link.tab then
    for _, t in ipairs(SE.GOBLIN_TABS) do if t.key == link.tab then where = L["%s > %s"]:format(where, t.label) end end
  end
  return L["Settings > %s"]:format(where)
end

local function linkShown(link)
  if link.page then return UI.PageShown(link.page) end
  return H.SettingsShown(link)
end

function UI.CreateHelpPage(parent, ctx)
  local page = { rows = {}, bodies = {}, ctx = ctx, topic = H.TOPICS[1].key }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  local function follow(link)
    if link.page then return ctx.Go(link.page) end
    ctx.Go("settings")
    local sp = ctx.Page("settings")
    if sp and sp.Open then sp:Open(link.settings, link.tab) end
  end

  -- left: topic list
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  for i, t in ipairs(H.Topics()) do
    local row = CreateFrame("Button", nil, left)
    row:SetHeight(LIST_ROW)
    row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, -(4 + (i - 1) * LIST_ROW))
    row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, -(4 + (i - 1) * LIST_ROW))
    row.key = t.key
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    S.SelectFill(row.sel, true)
    row.sel:Hide()
    row.selBar = row:CreateTexture(nil, "ARTWORK")
    row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.selBar:SetWidth(2)
    S.SetColor(row.selBar, C.gold)
    row.selBar:Hide()
    row:SetHighlightTexture(WHITE, "ADD")
    local hl = row:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    row.name = S.Text(row, S.FONT_NORMAL, "LEFT", C.text)
    row.name:SetPoint("LEFT", row, "LEFT", 12, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.name:SetText(t.title)
    row:SetScript("OnClick", function() page:Select(t.key) end)
    local sep = row:CreateTexture(nil, "BACKGROUND")
    sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
    sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
    S.SetColor(sep, C.rowline)
    page.rows[t.key] = row
  end

  -- right: the topic's title and its questions, scrolling
  local right = S.Panel(f, { role = "main" })
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local title = S.Text(right, S.FONT_TITLE, "LEFT", C.head)
  title:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -12)
  title:SetPoint("RIGHT", right, "RIGHT", -PAD, 0)
  page.title = title
  local rule = S.Divider(right, C.accent, 0.55)
  rule:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -38)
  rule:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, -38)
  local scroll = CreateFrame("ScrollFrame", nil, right)
  scroll:EnableMouseWheel(true)
  scroll:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -46)
  scroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD - 6, 8)
  page.scroll = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(CONTENT_W, 400)
  scroll:SetScrollChild(content)
  local sync = S.ScrollIndicator(right, scroll, content, PAD + 3)

  -- One body per topic, each entry a question, its answer and the link button.
  for _, t in ipairs(H.Topics()) do
    local body = CreateFrame("Frame", nil, content)
    body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    body:SetWidth(CONTENT_W)
    body:Hide()
    body.entries = {}
    for _, e in ipairs(t.q) do
      local q = S.Text(body, S.FONT_NORMAL, "LEFT", C.accent)
      q:SetWordWrap(true)
      q:SetWidth(CONTENT_W - 4)
      q:SetText(e.q)
      local a = S.Text(body, S.FONT, "LEFT")
      a:SetWordWrap(true)
      a:SetWidth(CONTENT_W - 4)
      a:SetText(e.a)
      local btn
      if e.link then
        btn = S.Button(body, linkText(e.link), 120, 22, function() follow(e.link) end)
        S.FitWidth(btn, 120)
      end
      body.entries[#body.entries + 1] = { q = q, a = a, btn = btn, link = e.link }
    end
    page.bodies[t.key] = body
  end

  -- Place the selected topic's entries from the top (after a select, a text size or a skin change).
  function page.layout()
    local body = page.bodies[page.topic]
    if not body then return end
    local y = -4
    for _, e in ipairs(body.entries) do
      e.q:ClearAllPoints()
      e.q:SetPoint("TOPLEFT", body, "TOPLEFT", 2, y)
      y = y - math.ceil(e.q:GetStringHeight() or 14) - 4
      e.a:ClearAllPoints()
      e.a:SetPoint("TOPLEFT", body, "TOPLEFT", 2, y)
      y = y - math.ceil(e.a:GetStringHeight() or 14) - 6
      if e.btn then
        local on = linkShown(e.link)
        e.btn:SetShown(on)
        if on then
          e.btn:ClearAllPoints()
          e.btn:SetPoint("TOPLEFT", body, "TOPLEFT", 2, y)
          y = y - math.ceil(e.btn:GetHeight() or 22) - 6
        end
      end
      y = y - 10
    end
    body:SetHeight(math.max(1, -y))
    content:SetHeight(math.max(-y + 8, scroll:GetHeight() or 0))
    local range = scroll:GetVerticalScrollRange() or 0
    if (scroll:GetVerticalScroll() or 0) > range then scroll:SetVerticalScroll(range) end
    sync()
  end
  S.OnRelayout(function() if f:IsVisible() then page.layout() end end)

  function page.wheel(d)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, (scroll:GetVerticalScroll() or 0) - d * 36)))
    sync()
  end
  scroll:SetScript("OnMouseWheel", function(_, d) page.wheel(d) end)

  -- keepScroll: stay where the player is reading (a refresh); a pick from the list starts at the top.
  -- The list's label colours (the selected one is gold, or dark on a solid gold fill); re-run on a skin change.
  function page:PaintRows()
    for k, row in pairs(self.rows) do
      local c = k == self.topic and S.SideSelFg() or C.text
      row.name:SetTextColor(c[1], c[2], c[3])
    end
  end
  S.OnSkin(function() page:PaintRows() end)

  function page:Select(key, keepScroll)
    if not self.bodies[key] then key = H.TOPICS[1].key end
    self.topic = key
    for k, row in pairs(self.rows) do
      local on = k == key
      row.sel:SetShown(on)
      row.selBar:SetShown(on)
    end
    self:PaintRows()
    title:SetText(H.Topic(key).title)
    for k, body in pairs(self.bodies) do body:SetShown(k == key) end
    if not keepScroll then scroll:SetVerticalScroll(0) end
    if key == H.NEW then H.MarkSeen() end
    self.layout()
  end

  -- Refresh (every data change, skin change and show): the link buttons follow the mode and the modules; the
  -- reading place is kept.
  function page:Refresh() self:Select(self.topic, true) end
  A.Mode.Subscribe(function() if f:IsVisible() then page.layout() end end)
  A.Modules.Subscribe(function() if f:IsVisible() then page.layout() end end)

  return page
end

-- ## Public API -----------------------------------------------------------------

-- Show the Help page, on a topic when given (opens the window when nothing is on screen). False without a window.
function UI.OpenHelp(topic)
  local view = UI.WindowView()
  if not view or not view.pages.help then return false end
  view:SetPage("help")
  if topic then view.pages.help:Select(topic) end
  return true
end

-- The ? button: show Help; a second press leaves it.
function UI.ToggleHelp(view)
  local fresh
  view, fresh = UI.WindowView(view)
  if not view then return end
  if not fresh and view.page == "help" then view:CloseSettings() else view:SetPage("help") end
end
