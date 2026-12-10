-- The /fal bug dialog, drawn with the addon's Skin. The player picks where the bug is and what kind it is and may say
-- what happened; the report below updates as they do, and two read-only boxes hold it ready to copy: one line for
-- Discord and a GitHub link with the issue form filled in. Nothing is sent.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin

local W, H = 780, 470
local dialog

local function label(d, text)
  local fs = S.Text(d, S.FONT, "LEFT", S.C.muted)
  fs:SetText(text)
  return fs
end

local function build()
  local BR = A.BugReport
  local d = S.Dialog("AHLedgerBugReport", W, H, L["Report a bug"])
  d.pick = { area = "general", problem = "other" }

  -- 1-3. Where, what and their words: one row each, the controls in a column past the widest label.
  local where = label(d, L["1. Where is it?"])
  where:SetPoint("LEFT", d, "TOPLEFT", 14, -54)
  d.area = S.Dropdown(d, { width = 420,
    items = function()
      local out, group = {}, nil
      local titles = { core = L["Main pages"] }
      for _, g in ipairs(A.Modules.GROUPS) do titles[g.key] = g.label end
      for _, a in ipairs(BR.Areas()) do
        if a.group ~= group then group = a.group; out[#out + 1] = { title = titles[group] } end
        out[#out + 1] = { value = a.key, text = a.label }
      end
      return out
    end,
    get = function() return d.pick.area end,
    set = function(v) d.pick.area = v; d.area.Update(); d:Refresh() end })
  local what = label(d, L["2. What happens?"])
  what:SetPoint("LEFT", d, "TOPLEFT", 14, -84)
  d.problem = S.Dropdown(d, { width = 420,
    items = function()
      local out = {}
      for _, p in ipairs(BR.PROBLEMS) do out[#out + 1] = { value = p.key, text = p.label } end
      return out
    end,
    get = function() return d.pick.problem end,
    set = function(v) d.pick.problem = v; d.problem.Update(); d:Refresh() end })
  local said = label(d, L["3. In a few words:"])
  said:SetPoint("LEFT", d, "TOPLEFT", 14, -114)
  d.said = S.SearchBox(d, L["What you did and what you saw (optional)"], function() d:Refresh() end)
  d.said.edit:SetMaxLetters(BR.TEXT_MAX)

  -- What goes in the report, read-only.
  local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", d, "TOPLEFT", 14, -134)
  sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -34, 118)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetMaxLetters(0)
  eb:SetFontObject(ChatFontNormal or GameFontHighlight)
  eb:SetWidth(W - 60)
  eb:SetAutoFocus(false)
  eb:SetScript("OnEscapePressed", function() d:Hide() end)
  -- Read-only: a user edit is undone so the text stays exactly the report; copying still works.
  eb:SetScript("OnTextChanged", function(self, user)
    if user and d.text and self:GetText() ~= d.text then
      self:SetText(d.text)
      self:HighlightText()
    end
  end)
  sf:SetScrollChild(eb)
  d.edit = eb

  -- 4. Copy one of them.
  local send = label(d, L["4. Click a box, press Ctrl+C, then paste it in one place:"])
  send:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 14, 96)
  local dl = label(d, L["Discord #bugs"])
  dl:SetPoint("LEFT", d, "BOTTOMLEFT", 14, 77)
  local gl = label(d, L["GitHub (browser)"])
  gl:SetPoint("LEFT", d, "BOTTOMLEFT", 14, 49)
  d.discord = S.LinkBox(d, 10, "")
  d.github = S.LinkBox(d, 10, "")
  -- Each group's controls start past its widest label, measured again on each refresh (the text size may have changed).
  local function place()
    local top = 14 + math.max(where:GetStringWidth() or 0, what:GetStringWidth() or 0, said:GetStringWidth() or 0) + 10
    d.area.frame:ClearAllPoints()
    d.area.frame:SetPoint("LEFT", d, "TOPLEFT", top, -54)
    d.problem.frame:ClearAllPoints()
    d.problem.frame:SetPoint("LEFT", d, "TOPLEFT", top, -84)
    d.said:ClearAllPoints()
    d.said:SetPoint("LEFT", d, "TOPLEFT", top, -114)
    d.said:SetPoint("RIGHT", d, "TOPRIGHT", -14, -114)
    local col = 14 + math.max(dl:GetStringWidth() or 0, gl:GetStringWidth() or 0) + 10
    d.discord:ClearAllPoints()
    d.discord:SetPoint("LEFT", d, "BOTTOMLEFT", col, 77)
    d.discord:SetPoint("RIGHT", d, "BOTTOMRIGHT", -14, 77)
    d.github:ClearAllPoints()
    d.github:SetPoint("LEFT", d, "BOTTOMLEFT", col, 49)
    d.github:SetPoint("RIGHT", d, "BOTTOMRIGHT", -14, 49)
  end

  local note = S.Text(d, S.FONT_SMALL, "LEFT", S.C.dim)
  note:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 14, 16)
  note:SetText(L["Nothing is sent. No names, realms or gold amounts are in it."])
  local link = S.LinkBox(d, 200, A.LINKS.discord)
  link:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -14, 11)
  d.link = link
  local ask = S.Text(d, S.FONT, "RIGHT", S.C.muted)
  ask:SetPoint("RIGHT", link, "LEFT", -8, 0)
  ask:SetText(L["Join the Discord:"])
  note:SetPoint("RIGHT", ask, "LEFT", -12, 0)

  -- Rebuilds the report from the picks and the typed text.
  function d:Refresh()
    local env = self.env or {}
    env.area, env.problem, env.text = self.pick.area, self.pick.problem, self.said:GetText()
    place()
    local r = BR.Build(A.DB.Get(), env)
    self.report = r
    self.text = r.text
    local lines = 1
    for _ in r.text:gmatch("\n") do lines = lines + 1 end
    self.edit:SetText(r.text)
    self.edit:SetHeight(lines * 16 + 20)
    self.discord:SetValue(r.discord)
    self.github:SetValue(r.url)
  end

  dialog = d
  return d
end

-- Opens the dialog for env (A.BugReport.Env(): versions, the open page and its area). The area starts on the open
-- page's, the problem on "Lua error" when an error was caught this session, and the typed text starts empty.
function UI.ShowBugReport(env)
  local d = dialog or build()
  env = env or {}
  d.env = env
  d.pick.area = env.area or "general"
  d.pick.problem = (#(env.errors or A.ErrorLog or {}) > 0) and "error" or "other"
  d.area.Update()
  d.problem.Update()
  d.said:SetText("")
  d:Show()
  d:Refresh()
end
