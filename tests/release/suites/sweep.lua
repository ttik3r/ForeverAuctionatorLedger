-- sweep <state id> [skin= size= text= deep=1]: every control on one screen, clicked. The screen is opened, then
-- each control (list rows sampled: the first, middle and last of each list) gets a left click, a right click when it
-- takes one, every entry of a menu it opens, and for an edit box a set of awkward inputs with Enter. Between two
-- controls the screen is put back: menus and new windows closed, the saved data restored, the mode, skin, text size
-- and window size reset, the screen opened again. deep=1 also tries Shift, Ctrl and Alt on each control and hovers
-- every mouse-enabled frame for its tooltip.
local INPUTS = { "", "0", "-1", "12", "99999999999", "1.5", "abc", "Linen", "%s %d", "|cffff0000x|r", "[Linen Cloth]",
  "\195\188n\195\175c\195\184d\195\169 \230\188\162\229\173\151", string.rep("w", 200) }
local MAX_MENU = 14

return function(C)
  local States = dofile("tests/release/engine/states.lua")
  local Ids = dofile("tests/release/engine/ids.lua")
  local P = C.boot(C.opts)
  local A, PG, S = C.A, C.PG, C.Serialize
  local state = States.find(States.list(A, PG), C.name)
  if not state then
    C.emit("engine", "fail", C.unit, "no state " .. tostring(C.name))
    return C.finish(P)
  end
  local deep = C.opts.deep == "1"
  local Sk = A.UI.Skin

  local function roots()
    local r = state.roots and state.roots() or P.roots()
    local okRoots = {}
    for _, f in pairs(r) do if f then okRoots[#okRoots + 1] = f end end
    return okRoots
  end
  local function exclude() return { AuctionHouseFrame, PG.menu, GameTooltip } end

  A.Mode.Set(state.pro)
  P.settle()
  P.step("open")
  P.game("open " .. state.id, state.open, P)
  P.look(state.id, roots())

  -- the point the sweep returns to
  local snapshot = S.copy(AHLEDGER_DB)
  local theme, win = Sk.theme, P.window()
  local w0, h0 = win:GetWidth(), win:GetHeight()
  local offset = Sk.textOffset or 0
  local shown = {}
  for _, f in ipairs(UIParent._children) do if f._shown then shown[f] = true end end

  local function restore()
    PG.closeMenu()
    if PG.focus then PG.focus:ClearFocus() end
    if GameTooltip then GameTooltip:Hide() end
    PG.mouseMove(2, 2)
    for _, f in ipairs(UIParent._children) do
      if f._shown and not shown[f] then f:Hide() end
    end
    for f in pairs(shown) do if not f._shown then f:Show() end end
    S.restoreInto(AHLEDGER_DB, snapshot)
    A.UI.state.char, A.UI.state.ah = nil, nil -- page filters live outside the saved data
    A.Mode.Notify() -- the saved mode came back without the switch telling the UI
    if A.Mode.Pro() ~= state.pro then A.Mode.Set(state.pro) end
    if Sk.theme ~= theme then Sk.SetTheme(theme.name) end
    if (Sk.textOffset or 0) ~= offset then
      Sk.ApplyTextSize(offset); A.UI.RefreshSettings()
    end
    win = P.window()
    if win:GetWidth() ~= w0 or win:GetHeight() ~= h0 then win:SetSize(w0, h0) end
    if PG.mode == "ah" and not state.id:find("/ah/") then PG.setMode("standalone") end
    A.Data.Changed()
    if state.close then PG.safecall(state.close, P) end
    if win.peek and win.peek.frame and win.peek.frame:IsShown() then win.peek:Close() end
    PG.safecall(state.open, P)
    P.settle()
  end
  P.restore = restore

  -- the controls to try, by id; list rows sampled
  local byShape, order = {}, {}
  for _, c in ipairs(Ids.controls(PG, roots(), exclude())) do
    local shape = Ids.shape(c.id)
    if not byShape[shape] then byShape[shape] = {}; order[#order + 1] = shape end
    local g = byShape[shape]
    g[#g + 1] = c
  end
  local targets = {}
  for _, shape in ipairs(order) do
    local g = byShape[shape]
    local pick = {}
    if #g <= 5 then
      for i = 1, #g do pick[i] = i end
    else -- a list: its first, middle and last row
      pick = { 1, math.floor((#g + 1) / 2), #g }
    end
    for _, i in ipairs(pick) do
      local f = g[i].f
      targets[#targets + 1] = { id = g[i].id, label = Ids.label(f), edit = f._cname == "EditBox", kind = f._cname,
        text = Ids.text(f),
        right = (f._clicks and f._clicks.RightButtonUp or f._scripts and f._scripts.OnMouseUp) and true or false }
    end
  end
  C.record("STAT", "controls", #targets)

  -- the control again after a restore: by id, else by its kind and text (a page rebuilt in another place)
  local function current(t)
    local list = Ids.controls(PG, roots(), exclude())
    for _, c in ipairs(list) do if c.id == t.id then return c.f end end
    if t.text ~= "" then
      for _, c in ipairs(list) do if c.f._cname == t.kind and Ids.text(c.f) == t.text then return c.f end end
    end
  end

  local function tryMenu(t, how)
    if not P.menuOpen() then return end
    local entries = P.menu()
    C.record("STAT", "menu_entries", #entries)
    for i = 1, math.min(#entries, MAX_MENU) do
      local label = entries[i].label
      if label ~= "" and not label:find("^%-%-%-") then
        restore()
        local f = current(t)
        if not f then break end
        P.step(t.label .. " > menu " .. label)
        P.click(f, how)
        local now = P.menu()
        if now[i] then P.click(now[i].row) end
      end
    end
  end

  local tried = 0
  for _, t in ipairs(targets) do
    restore()
    local f = current(t)
    if f then
      tried = tried + 1
      P.step(t.label)
      if t.edit then
        for _, s in ipairs(INPUTS) do
          restore()
          f = current(t)
          if not f then break end
          P.type(f, s, { enter = true })
        end
        restore()
        f = current(t)
        if f then P.type(f, "Linen"); P.escape() end
      else
        P.click(f)
        tryMenu(t, nil)
        if t.right then
          restore(); f = current(t)
          if f then P.step(t.label .. " (right)"); P.rightClick(f); tryMenu(t, { button = "RightButton" }) end
        end
        if deep then
          for _, m in ipairs({ { shift = true }, { ctrl = true }, { alt = true } }) do
            restore(); f = current(t)
            if f then P.click(f, m) end
          end
        end
      end
    else
      C.record("STAT", "vanished", t.id)
    end
  end
  C.record("STAT", "controls_tried", tried)

  if deep then -- every frame that reacts to the mouse, for its tooltip
    restore()
    P.step("hover")
    local seen = {}
    for _, e in ipairs(PG.frameOrder()) do
      local f = e.f
      local okRoot = false
      for _, r in ipairs(roots()) do if Ids.under(f, r) then okRoot = true end end
      if okRoot and f._mouse and f._scripts and f._scripts.OnEnter and not seen[Ids.shape(Ids.path(f))] then
        seen[Ids.shape(Ids.path(f))] = true
        P.hover(f)
      end
    end
  end
  restore()
  P.look(state.id .. " after the sweep", roots())
  C.finish(P)
end
