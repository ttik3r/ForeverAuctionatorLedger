-- P, the simulated player journeys drive. Every action goes through the mock's real input path (hit test, mouse
-- down/up, keys, typed characters), counts as a player's press for the Guard, lets the UI settle (timers, OnUpdate,
-- the window's data refresh) and is followed by the per-step checks (engine/checks.lua). Problems never stop a
-- journey: they are recorded and the journey goes on, as a player would.
--
-- Targets: a frame, a label ("Stats", the text a control shows, colour codes and textures left out), or a spec
-- { text =, pattern =, path = (suffix of the widget path, "view/gear"), within = frame, n = nth match, kind = "Button" }.
local Ids = dofile("tests/release/engine/ids.lua")
local Checks = dofile("tests/release/engine/checks.lua")
local Serialize = dofile("tests/release/engine/serialize.lua")

local Driver = {}

-- ctx: { PG, A, Guard, emit(kind, severity, where, msg, detail), trace(line), unit }
function Driver.new(ctx)
  local PG, A, Guard = ctx.PG, ctx.A, ctx.Guard
  local P = { PG = PG, A = A, Guard = Guard, unit = ctx.unit, steps = 0, stepName = "start", timings = {} }
  local checks = Checks.new(PG, ctx.emit)
  P.checks = checks
  P.SETTLE = { 0, 0.15, 0.15, 0.15, 0.15 } -- one action's frames: a data refresh (UI.DATA_REFRESH 0.5 s) lands

  local function where(desc) return ctx.unit .. " > " .. P.stepName .. (desc and (" > " .. desc) or "") end
  P.where = where
  function P.emit(kind, severity, desc, msg, detail) ctx.emit(kind, severity, where(desc), msg, detail) end

  -- A visible frame tree to check geometry against: the main window when shown.
  function P.window() return A.UI.GetWindow and A.UI.GetWindow() or nil end
  function P.view() local w = P.window(); return w and w.view end

  function P.settle(times)
    for _, dt in ipairs(times or P.SETTLE) do PG.tick(dt) end
  end

  -- The core of every action: trace it, run it (as a press when `press`), settle, time it, check.
  local function act(desc, press, fn, ...)
    P.steps = P.steps + 1
    ctx.trace(string.format("%4d %s: %s", P.steps, P.stepName, desc))
    Guard.action = desc
    local t0 = os.clock()
    local ok, err
    if press then ok, err = pcall(Guard.press, fn, ...) else ok, err = pcall(fn, ...) end
    if not ok then P.emit("engine", "fail", desc, "action failed: " .. tostring(err), debug.traceback()) end
    P.settle()
    local ms = (os.clock() - t0) * 1000
    P.timings[#P.timings + 1] = { ms, where(desc) }
    checks:step(where(desc), P.window())
    return ok and err or nil
  end
  P.act = act

  -- A named stretch of a journey ("open Stats"); the report groups problems under it.
  function P.step(name) P.stepName = name end
  -- A problem the journey causes on purpose (kind, Lua pattern on the message): reported as a note, not a failure.
  function P.allow(kind, pattern) ctx.allow(kind, pattern) end

  -- ---------------------------------------------------------------- finding controls
  local function matches(c, spec)
    local f = c.f
    if spec.kind and f._cname ~= spec.kind then return false end
    if spec.path and not (c.id == spec.path or c.id:sub(-#spec.path - 1) == "/" .. spec.path) then return false end
    if spec.text or spec.pattern then
      local t = Ids.text(f)
      if spec.text and t ~= spec.text and t:lower() ~= spec.text:lower() then return false end
      if spec.pattern and not t:find(spec.pattern) then return false end
    end
    return true
  end
  local function toSpec(target)
    if type(target) == "string" then return { text = target } end
    return target
  end
  -- Matching controls, the ones a click reaches first, then any under another frame (a click on those is blocked).
  function P.all(target)
    local spec = toSpec(target) or {}
    local out, under = {}, {}
    for _, c in ipairs(Ids.controls(PG, spec.within and { spec.within } or nil, nil, nil, true)) do
      if matches(c, spec) then
        if c.covered then under[#under + 1] = c else out[#out + 1] = c end
      end
    end
    for _, c in ipairs(under) do out[#out + 1] = c end
    return out
  end
  -- The control a target names ({ f, x, y, id }), or nil.
  function P.find(target)
    if type(target) == "table" and (target._cname or target._ctype) then
      for _, c in ipairs(Ids.controls(PG, nil, nil, nil, true)) do if c.f == target then return c end end
      local x, y = target:GetCenter()
      if x and target:IsVisible() then return { f = target, x = x, y = y, id = Ids.path(target) } end
      return nil
    end
    local spec = toSpec(target)
    local list = P.all(spec)
    return list[spec.n or 1]
  end
  function P.has(target) return P.find(target) ~= nil end
  local function describe(target)
    if type(target) == "string" then return '"' .. target .. '"' end
    if type(target) == "table" and (target._cname or target._ctype) then return Ids.label(target) end
    local spec = target or {}
    return "{" .. (spec.text and ("text=" .. spec.text .. " ") or "") .. (spec.pattern and ("pattern=" .. spec.pattern .. " ") or "")
      .. (spec.path and ("path=" .. spec.path) or "") .. "}"
  end
  P.describe = describe

  -- ---------------------------------------------------------------- mouse
  local function mods(o)
    o = o or {}
    return o.shift == true, o.ctrl == true, o.alt == true
  end
  local function press(x, y, button, o)
    local b = (button == "RightButton" or button == 2) and 2 or 1
    PG.mouseMove(x, PG.SH - y)
    PG.setMods(mods(o))
    PG.mouseDown(x, PG.SH - y, b)
    PG.mouseUp(x, PG.SH - y, b)
    PG.setMods()
  end

  -- Clicks a control the way a player does: the mouse onto it, down, up. o: { button = "RightButton", shift, ctrl,
  -- alt, quiet = no finding when it is missing, dx / dy = pixels from its middle (a row whose middle is another control) }.
  -- Returns true when the click landed on the control (or a child).
  function P.click(target, o)
    o = o or {}
    local c = P.find(target)
    local desc = (o.button == "RightButton" and "right-click " or "click ") .. (o.shift and "shift+" or "")
      .. (o.ctrl and "ctrl+" or "") .. (o.alt and "alt+" or "") .. describe(target)
    if not c then
      if not o.quiet then
        P.steps = P.steps + 1
        ctx.trace(string.format("%4d %s: %s (not on screen)", P.steps, P.stepName, desc))
        P.emit("missing-control", "fail", desc, "no visible control " .. describe(target))
      end
      return false
    end
    c.x, c.y = c.x + (o.dx or 0), c.y + (o.dy or 0)
    PG.tick(0)
    PG.mouseMove(c.x, PG.SH - c.y)
    local got = PG.hover
    local landed = got == c.f or (got and Ids.under(got, c.f)) or false
    if not landed then
      P.emit("click-blocked", "fail", desc, "the click on " .. Ids.label(c.f) .. " landed on " .. Ids.label(got))
    end
    act(desc, true, press, c.x, c.y, o.button, o)
    return landed
  end
  function P.rightClick(target, o) o = o or {}; o.button = "RightButton"; return P.click(target, o) end
  function P.shiftClick(target, o) o = o or {}; o.shift = true; return P.click(target, o) end
  function P.ctrlClick(target, o) o = o or {}; o.ctrl = true; return P.click(target, o) end
  function P.altClick(target, o) o = o or {}; o.alt = true; return P.click(target, o) end

  -- Moves the mouse onto a control (or a frame that only shows a tooltip) and returns the tooltip text (plain) or nil.
  function P.hover(target, o)
    local c = P.find(target)
    o = o or {}
    if not c and type(target) == "table" and target.GetCenter then
      local x, y = target:GetCenter()
      if x then c = { f = target, x = x, y = y } end
    end
    if not c then P.emit("missing-control", "fail", "hover " .. describe(target), "nothing to hover: " .. describe(target)); return nil end
    local x, y = c.x + (o.dx or 0), c.y + (o.dy or 0)
    act("hover " .. describe(target), false, function() PG.mouseMove(x, PG.SH - y) end)
    return P.tooltip()
  end
  function P.tooltip()
    local s = Checks.tooltipText()
    return s and Ids.plain(s:gsub("\n", " \n ")) or nil
  end
  function P.unhover() act("move the mouse away", false, function() PG.mouseMove(2, 2) end) end

  function P.wheel(target, delta)
    local c = P.find(target)
    if not c then P.emit("missing-control", "fail", "wheel " .. describe(target), "nothing to scroll: " .. describe(target)); return end
    act("wheel " .. tostring(delta) .. " on " .. describe(target), true, PG.wheel, c.x, PG.SH - c.y, delta)
  end

  -- Drags a frame by (dx, dy) screen pixels with the left button, in steps (a window move, a resize grip, a slider).
  function P.drag(target, dx, dy)
    local c = P.find(target)
    if not c then P.emit("missing-control", "fail", "drag " .. describe(target), "nothing to drag: " .. describe(target)); return end
    act(string.format("drag %s by %d,%d", describe(target), dx, dy), true, function()
      local sx, sy = c.x, PG.SH - c.y
      PG.mouseMove(sx, sy)
      PG.mouseDown(sx, sy, 1)
      for i = 1, 5 do PG.mouseMove(sx + dx * i / 5, sy - dy * i / 5); PG.tick(0) end
      PG.mouseUp(sx + dx, sy - dy, 1)
    end)
  end

  -- ---------------------------------------------------------------- the Tooltip Editor (FAL-552)
  -- Opens it the way a player does: Settings > Tooltips > Tooltip Editor, then its button. Returns UI.TooltipEditor, or nil.
  function P.tipEditor()
    local TE = A.UI.TooltipEditor
    if TE.Shown() then return TE end
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("tooltips", "tooltip")
    P.click(page.tipEditorBtn)
    if not TE.Shown() then P.emit("missing-control", "fail", "open the Tooltip Editor", "its button did not open it"); return nil end
    return TE
  end
  -- Scrolls the editor's list until control f (inside it) is in view.
  local function tipReveal(f, what)
    local list = f:GetParent()
    while list and list._cname ~= "ScrollFrame" do list = list:GetParent() end
    if not list then return end
    for _ = 1, 60 do
      local _, y = f:GetCenter()
      if not y or (y > list:GetBottom() + 12 and y < list:GetTop() - 12) then break end
      local range = list:GetVerticalScrollRange() or 0
      local at = list:GetVerticalScroll() or 0
      local to = math.max(0, math.min(range, at + (y < list:GetBottom() + 12 and 40 or -40)))
      if to == at then break end
      P.press("scroll the editor's list to " .. what, list.SetVerticalScroll, list, to)
    end
  end
  -- Picks `value` in the editor's Sell verdict goes (key verdictAt) or Disenchant priced at (key deAH) dropdown.
  function P.tipChoose(key, value)
    local TE = P.tipEditor()
    if not TE then return false end
    P.press("list every line", TE.SetOnlyItem, false)
    local label
    for _, o in ipairs(key == "deAH" and A.Tooltip.DE_AH or A.Tooltip.VERDICT_AT) do
      if (o.key or o.value) == value then label = o.label or o.text end
    end
    local r = TE.Extras()[key]
    if not (r and r.control and label) then P.emit("missing-control", "fail", "pick " .. tostring(value), "the editor has no " .. key .. " choice"); return false end
    tipReveal(r.control, key)
    return P.choose(r.control, label)
  end
  -- Clicks the editor's sample button whose sample has key `key` (gear, boe, trade, consumable, recipe, crate, mob, node).
  function P.tipSample(key)
    local TE = P.tipEditor()
    if not TE then return false end
    local want
    for i, s in ipairs((TE.Samples())) do if s.key == key then want = i end end
    for _, e in ipairs(PG.frameOrder()) do
      if want and e.f.teSample == want and e.f:IsVisible() then return P.click(e.f) end
    end
    P.emit("missing-control", "fail", "pick the " .. key .. " sample", "no button for it")
    return false
  end
  -- Sets line `key` (or a switch around the block: lastTrades, hint, sellPrice) to `mode` with its button in the editor's
  -- list, every line listed (Only this item's lines off) and the list scrolled to it. Returns the click's result.
  function P.tipLine(key, mode)
    local TE = P.tipEditor()
    if not TE then return false end
    if TE.Rows()[key] then P.press("list every line", TE.SetOnlyItem, false) end
    local r = TE.Rows()[key] or TE.Extras()[key]
    local btn = r and r.modes and r.modes[mode]
    if not btn then P.emit("missing-control", "fail", "set " .. key .. " to " .. mode, "the editor has no such button"); return false end
    tipReveal(btn, key)
    return P.click(btn)
  end

  -- ---------------------------------------------------------------- keyboard
  local function chars(s)
    local out = {}
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch end
    return out
  end
  -- Clicks an edit box, clears it, types `text`; o.enter presses Enter after, o.keep keeps what was there.
  function P.type(target, text, o)
    o = o or {}
    local c = P.find(target)
    if not c then P.emit("missing-control", "fail", "type into " .. describe(target), "no edit box " .. describe(target)); return end
    if PG.focus ~= c.f then
      act("click into " .. describe(target), true, press, c.x, c.y)
    end
    local box = PG.focus
    if box ~= c.f then
      P.emit("no-focus", "fail", "type into " .. describe(target), "the click did not focus " .. Ids.label(c.f) ..
        " (focus: " .. Ids.label(box) .. ")")
      return
    end
    checks.typed = checks.typed or {}
    if #text >= 2 then checks.typed[text] = true end
    for word in text:gmatch("%S+") do if #word >= 2 then checks.typed[word] = true end end
    act(string.format("type %q into %s", text, describe(target)), true, function()
      if not o.keep then
        box._hl = true
        PG.key("Backspace")
      end
      for _, ch in ipairs(chars(text)) do PG.char(ch); PG.tick(0) end
    end)
    if o.enter then P.key("Enter") end
  end
  function P.key(name) act("press " .. name, true, PG.key, name) end
  function P.escape() P.key("Escape") end
  function P.enter() P.key("Enter") end

  -- ---------------------------------------------------------------- menus
  function P.menuOpen() return PG.menu ~= nil and PG.menu:IsShown() end
  -- The open menu's entries, in view or scrolled out of it (a long menu scrolls, UI.OpenMenu): { label, i, row (nil
  -- while scrolled out of view) }. P.menuRow(i) wheels entry i into view.
  function P.menu()
    local out = {}
    if not P.menuOpen() then return out end
    local m = PG.menu
    for i, e in ipairs(m._entries) do
      local k = i - m._off
      out[i] = { label = Ids.plain(e.kind == "divider" and "------------" or (e.text or "")), i = i,
        row = k >= 1 and k <= m._vis and m._rows[k] or nil }
    end
    return out
  end
  -- The row of the open menu's entry i, after the wheel brings it into view, as a player would.
  function P.menuRow(i)
    local m = PG.menu
    while P.menuOpen() and i - m._off > m._vis do P.wheel(m, -1) end
    while P.menuOpen() and i - m._off < 1 do P.wheel(m, 1) end
    return P.menuOpen() and m._rows[i - m._off] or nil
  end
  -- Clicks the open menu's entry `label` (exact, else the first that starts with it), scrolled into view first.
  function P.pick(label)
    local hit
    for _, e in ipairs(P.menu()) do if e.label == label then hit = e; break end end
    if not hit then for _, e in ipairs(P.menu()) do if e.label:sub(1, #label) == label then hit = e; break end end end
    if not hit then
      local names = {}
      for _, e in ipairs(P.menu()) do names[#names + 1] = e.label end
      P.emit("missing-control", "fail", "pick " .. label, "no menu entry \"" .. label .. "\" (menu: " ..
        (P.menuOpen() and table.concat(names, " | ") or "closed") .. ")")
      return false
    end
    return P.click(P.menuRow(hit.i))
  end
  -- Opens a dropdown or context menu and picks an entry.
  function P.choose(opener, label, o)
    P.click(opener, o)
    return P.pick(label)
  end

  -- ---------------------------------------------------------------- reading the screen
  -- The drawn text, one line per FontString (the renderer draws a string in runs: words, wrapped lines).
  function P.text()
    local t, last = {}, nil
    for _, p in ipairs(PG.drawList(true)) do
      if p.k == "t" and p.s then
        if p.o ~= nil and p.o == last and #t > 0 then
          local sep = t[#t]:find("%s$") and "" or " "
          t[#t] = t[#t] .. sep .. p.s
        else
          t[#t + 1] = p.s
        end
        last = p.o
      end
    end
    for i, s in ipairs(t) do t[i] = Ids.plain(s) end
    return table.concat(t, "\n")
  end
  function P.sees(s) return P.text():find(s, 1, true) ~= nil end
  function P.see(s, why)
    if not P.sees(s) then P.emit("expectation", "fail", "see " .. s, (why or ("\"" .. s .. "\" is not on screen"))) end
  end
  function P.notSee(s, why)
    if P.sees(s) then P.emit("expectation", "fail", "not see " .. s, (why or ("\"" .. s .. "\" is still on screen"))) end
  end
  function P.expect(cond, msg, detail)
    if not cond then P.emit("expectation", "fail", nil, msg, detail) end
    return cond and true or false
  end
  function P.eq(got, want, msg)
    if got ~= want then P.emit("expectation", "fail", nil, msg .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
    return got == want
  end

  -- A checkpoint: the per-step checks plus the full layout scan over the visible add-on surfaces. The item peek is
  -- a popover that may lie over the window's rows on a narrow screen, so while it is open it is scanned without them.
  function P.roots()
    local roots = {}
    local win = P.window()
    local peek = win and win.peek and win.peek.frame
    if peek and peek:IsVisible() then roots[#roots + 1] = peek
    elseif win and win:IsVisible() then roots[#roots + 1] = win end
    local panel = A.UI.AHPanelFrame and A.UI.AHPanelFrame()
    if panel and panel:IsVisible() then roots[#roots + 1] = panel end
    local de = A.UI.DisenchantFrame and A.UI.DisenchantFrame()
    if de and de:IsVisible() then roots[#roots + 1] = de end
    return roots
  end
  function P.look(name, roots)
    local w = where("look " .. (name or ""))
    ctx.trace(string.format("     %s: look %s", P.stepName, name or ""))
    checks:step(w, P.window())
    checks:layout(w, roots or P.roots())
  end

  -- ---------------------------------------------------------------- the game around the add-on
  function P.slash(line) act(line, true, PG.slash, line) end
  -- Runs fn as a press of the player's (a key binding, a click on a frame the engine does not model).
  function P.press(desc, fn, ...) return act(desc, true, fn, ...) end
  -- Something the game does on its own (an event, a timer): not a press.
  function P.game(desc, fn, ...) return act(desc, false, fn, ...) end
  function P.event(name, ...) local a = { ... }; act("event " .. name, false, function() PG.fireEvent(name, unpack(a)) end) end
  -- Lets time pass: timers and OnUpdate run in slices of at most 5 minutes.
  function P.wait(sec)
    act(string.format("wait %gs", sec), false, function()
      local left = sec
      while left > 0 do
        local dt = math.min(left, sec > 600 and 300 or sec > 30 and 5 or 0.25)
        PG.tick(dt); left = left - dt
      end
    end)
  end
  function P.nextDay()
    local now = time()
    local secs = 86400 - (now % 86400) + 60
    P.wait(secs)
  end

  function P.pro() return A.Mode.Pro() end
  -- Switches modes with the goblin logo, as a player does.
  function P.mode(pro)
    if A.Mode.Pro() == (pro and true or false) then return end
    local view = P.view()
    if view and view.gob and view.gob:IsVisible() then P.click(view.gob)
    else P.slash("/fal pro " .. (pro and "on" or "off")) end
    P.expect(A.Mode.Pro() == (pro and true or false), "the mode switch did not change the mode")
  end
  -- A page by its nav tab (clicked) or, without a tab, the slash command a player would type.
  function P.open(key)
    local view = P.view()
    if not (P.window() and P.window():IsVisible()) then P.slash("/fal") view = P.view() end
    if key == "settings" then
      if view.page ~= "settings" then P.click(view.gear) end
    elseif key == "help" then
      if view.page ~= "help" then P.click(view.helpBtn) end
    elseif view.tradeTabs and view.tradeTabs[key] and view.tradeTabs[key]:IsVisible() then
      P.click(view.tradeTabs[key])
    elseif view.tabs and view.tabs[key] and view.tabs[key]:IsVisible() then
      P.click(view.tabs[key])
    else
      P.slash("/fal " .. (key == "helpers" and "services" or key)) -- the Services page keeps its internal key
    end
  end
  -- A card of the Settings page, reached as a player does: its group's row, the card's tab, the page scrolled so the
  -- card is at the top and its settings are under it (cards are always open). Returns the card ({ frame, body, ... }),
  -- or nil with a missing-control failure.
  function P.settingsCard(section, card)
    local page = P.view().pages.settings
    local def = A.Settings.CardDef(section, card)
    if page.changedOnly then P.click(page.allBtn) end
    P.click(page.rows[section])
    local tr = def and page.tabRows[section] and page.tabRows[section][def.tab]
    if tr and page.tab ~= def.tab then P.click(tr) end
    local c = page.cards[card]
    if not (c and c.frame:IsVisible()) then
      P.emit("missing-control", "fail", "settings card " .. section .. "/" .. card, "the " .. tostring(page.section) .. " section has no card " .. card)
      return nil
    end
    local list = page.scroll
    local to = math.max(0, math.min(list:GetVerticalScrollRange() or 0, (list:GetVerticalScroll() or 0) + list:GetTop() - 10 - (c.frame:GetTop() or 0)))
    if to ~= (list:GetVerticalScroll() or 0) then P.press("scroll Settings to the " .. card .. " card", list.SetVerticalScroll, list, to) end
    return c
  end
  -- Wheels the Settings page (page.scroll) until the control is on screen where a click reaches it, as a player does.
  function P.settingsReach(f)
    local page = P.view().pages.settings
    local function onScreen()
      if not (f and f:IsVisible()) then return false end
      for _, c in ipairs(Ids.controls(PG, { f }, nil, nil, true)) do
        if c.f == f then return not c.covered end
      end
      return false
    end
    if onScreen() then return true end
    for _, delta in ipairs({ -2, 2 }) do
      while true do
        local before = page.scroll:GetVerticalScroll()
        P.wheel(page.scroll, delta)
        if onScreen() then return true end
        if page.scroll:GetVerticalScroll() == before then break end
      end
    end
    P.emit("missing-control", "fail", "reach " .. Ids.label(f), "the control never scrolled into view: " .. Ids.label(f))
    return false
  end
  -- The card the old Data & backups tabs (export, import, backups, prices, danger) moved to: Your data > Export, import
  -- and backups, Prices and deals > Price history, or Your data > Danger zone.
  function P.settingsData(tab)
    if tab == "prices" then return P.settingsCard("market", "history") end
    if tab == "danger" then return P.settingsCard("yours", "danger") end
    return P.settingsCard("yours", "backup")
  end
  function P.ah(open)
    if open then
      act("open the Auction House", false, PG.setMode, "ah")
    else
      act("close the Auction House", false, function()
        if AuctionHouseFrame and AuctionHouseFrame:IsShown() then AuctionHouseFrame:Hide() end
        PG.fireEvent("AUCTION_HOUSE_CLOSED")
        PG.mode = "standalone"
      end)
    end
  end
  function P.scan() act("an Auctionator scan finishes", false, PG.data.fireScan) end
  -- Auctionator holds no prices at all (PG.data.emptyMarket): Disenchant, Vendor, Sniper and the Plan have no deals to list.
  function P.emptyMarket() act("Auctionator holds no prices", false, PG.data.emptyMarket) end
  function P.combat(on)
    act(on and "enter combat" or "leave combat", false, function()
      PG.inCombat = on and true or false
      PG.fireEvent(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
    end)
  end

  -- Setup shortcuts for a journey's starting point (not what it tests): skin, window size, text size.
  function P.skin(name) act("skin " .. name, false, function() A.UI.Skin.SetTheme(name) end) end
  function P.size(w, h)
    act(string.format("window size %dx%d", w, h), false, function() P.window():SetSize(w, h) end)
  end
  -- key: a Settings.TEXT_SIZES key, or "largest" for the one with the biggest offset (as child.lua's text= option)
  function P.textSize(key)
    if key == "largest" then
      local best
      for _, t in ipairs(A.Settings.TEXT_SIZES) do if not best or t.offset > best.offset then best = t end end
      key = best.key
    end
    act("text size " .. tostring(key), false, function()
      local st = A.UI.Settings()
      A.Settings.SetTextSize(st, key)
      A.UI.Skin.ApplyTextSize(A.Settings.TextOffset(st))
      A.UI.RefreshSettings()
      A.Data.Changed()
    end)
  end

  function P.db() return AHLEDGER_DB end
  function P.calls(name, from) return Guard.count(name, from) end
  function P.mark() return #Guard.calls end

  -- The run's end checks: what would be saved.
  function P.finish()
    P.stepName = "end"
    checks:errors(where())
    checks:chat(where())
    checks:savedData(where("saved variables"))
  end

  P.Ids, P.Serialize = Ids, Serialize
  return P
end

return Driver
