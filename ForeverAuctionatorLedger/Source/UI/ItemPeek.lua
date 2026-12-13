-- Item peek (AHL-150): the Market detail of one item in a drawer beside the window, so a click on an item row
-- (Bags, Activity, Stats, Goldmaking) shows its price and chart while the page stays. It docks outside the
-- window's right edge, else its left edge, else over the window's right side when the screen has room on
-- neither. It wears the window's frame (AHL-199). Open in Market (and Shift-click on a row, UI.ShowItem) opens the
-- Market page instead; Close, Escape, hiding the window and opening Market close it. See docs/design.md, "Item peek".
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local M = A.Market

local WIDTH = 420 -- the content box; the Market detail's own minimum is 400
local GAP = 4     -- between the window and the docked drawer
local PAD = 8

function UI.CreateItemPeek(win)
  local peek = {}
  -- the window's own frame template, so the drawer wears the window's border (Skin.DecorateDrawer)
  local f
  for _, template in ipairs({ "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
    local ok, frame = pcall(CreateFrame, "Frame", nil, win, template)
    if ok and frame then f = frame; break end
  end
  if not f then error("no usable frame template") end
  pcall(ButtonFrameTemplate_HidePortrait, f)
  pcall(ButtonFrameTemplate_HideButtonBar, f)
  if f.Inset then f.Inset:Hide() end
  -- above the page it may cover (and the resize grip), its border with it; set before the body so it stacks on both
  local lvl = win:GetFrameLevel() + 100
  f:SetFrameLevel(lvl)
  if f.NineSlice then f.NineSlice:SetFrameLevel(lvl) end
  f:EnableMouse(true) -- a click on the drawer never reaches the page under it
  S.SkinRoot(f)
  f:Hide()
  peek.frame = f

  -- The content box, inset like the window's view, with its own page backdrop under the theme's panel fill: docked
  -- outside the window nothing is under it, and a theme's panel may be see-through (Classic).
  local body = S.Panel(f, { role = "side" })
  S.Backdrop(body)
  peek.body = body

  -- The hint and the actions ride in the frame's title strip, as the window's gold, gear and close do in its own.
  local bar = CreateFrame("Frame", nil, f)

  -- the frame per the theme, and the drawer as wide as the content box plus the window's side insets
  local function dress()
    S.DecorateDrawer(f)
    local pad, top = S.Metric("winPad"), S.Metric("winTop") or 28
    f:SetWidth(WIDTH + 2 * pad)
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -top)
    body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, S.Metric("winBottom"))
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 4, -2)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -2)
    bar:SetHeight(top - 4)
  end

  -- What MarketDetail reads from the Market page: the item, the filters and our records, Refresh and TogglePin.
  local mv = {}
  function mv.Extra() return UI.Extra() end
  function mv:Refresh() peek:Refresh() end
  function mv:TogglePin(key)
    M.TogglePin(UI.Settings(), key, A.DB.Get(), time())
    peek:Refresh()
  end
  peek.mv = mv

  local close = S.FitWidth(S.Button(bar, L["Close"], 56, nil, function() peek:Close() end), 56)
  close:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  local open = S.FitWidth(S.Button(bar, L["Open in Market"], 110, nil, function()
    if mv.sel then UI.OpenItem(mv.sel) end
  end), 110)
  open:SetPoint("RIGHT", close, "LEFT", -4, 0)
  local hint = S.Text(bar, S.FONT_SMALL, "LEFT", C.muted)
  hint:SetPoint("LEFT", bar, "LEFT", 2, 0)
  hint:SetPoint("RIGHT", open, "LEFT", -8, 0)
  hint:SetWordWrap(false)
  hint:SetText(L["Shift-click a row: Market"])
  peek.openButton, peek.closeButton = open, close

  local det = UI.CreateMarketDetail(body, mv)
  det.frame:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -PAD)
  det.frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -PAD, PAD)
  peek.detail = det

  -- "right" | "left" | "inside": where the last Place put the drawer.
  function peek:Place()
    dress()
    local scale = win:GetEffectiveScale()
    local l, r = win:GetLeft(), win:GetRight()
    local screenW = UIParent:GetRight() * UIParent:GetEffectiveScale()
    local need = (f:GetWidth() + GAP) * scale
    local side = "inside"
    if r and r * scale + need <= screenW then side = "right"
    elseif l and l * scale - need >= 0 then side = "left" end
    f:ClearAllPoints()
    if side == "right" then
      f:SetPoint("TOPLEFT", win, "TOPRIGHT", GAP, 0)
      f:SetPoint("BOTTOMLEFT", win, "BOTTOMRIGHT", GAP, 0)
    elseif side == "left" then
      f:SetPoint("TOPRIGHT", win, "TOPLEFT", -GAP, 0)
      f:SetPoint("BOTTOMRIGHT", win, "BOTTOMLEFT", -GAP, 0)
    else
      -- under the nav row, so its tabs and buttons stay reachable
      local pad = S.Metric("winPad")
      f:SetPoint("TOPRIGHT", win.view.nav, "BOTTOMRIGHT", 0, -GAP)
      f:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -pad, S.Metric("winBottom"))
    end
    self.side = side
  end

  function peek:Refresh()
    if not f:IsVisible() or not A.DB.ready or not mv.sel then return end
    local now = time()
    mv.ours = M.OurItems(A.DB.Get(), now - now % 60)
    local ok, err = pcall(det.Refresh, det)
    if not ok then UI.LogOnce("peek", "Item peek error: " .. tostring(err)) end
  end

  -- key: a Market key ("2589", "n:Linen Cloth").
  function peek:Open(key)
    mv.sel = key
    f:Show()
    self:Place()
    self:Refresh()
  end

  function peek:Close() f:Hide() end
  function peek:Key() return f:IsShown() and mv.sel or nil end

  -- Escape closes the drawer first (out of combat; in combat it goes on and closes the window with it).
  UI.SetKeyboard(f, true)
  f:SetScript("OnKeyDown", function(self, key)
    local esc = key == "ESCAPE"
    if UI.SetPropagate(self, not esc) and esc then peek:Close() end
  end)

  win:HookScript("OnHide", function() peek:Close() end)
  win:HookScript("OnDragStop", function() if f:IsShown() then peek:Place() end end)
  win:HookScript("OnSizeChanged", function() if f:IsShown() then peek:Place() end end)
  S.OnRelayout(function() if f:IsShown() then peek:Place(); peek:Refresh() end end)
  A.Modules.Subscribe(function() if not A.Modules.On("market") then peek:Close() end end)
  A.Data.Subscribe(function() peek:Refresh() end)
  local function onItemInfo()
    if f:IsVisible() and M.waiting then M.waiting = false; peek:Refresh() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemInfo)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemInfo)

  return peek
end
