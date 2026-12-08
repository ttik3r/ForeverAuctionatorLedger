-- EllesmereUI support, through its public Skinning API (SKINNING_API.md in EllesmereGaming/EllesmereUI). At login the
-- addon registers with EllesmereUI.RegisterSkin; EllesmereUI calls back with its facade, at login or later, unless its
-- player turned third-party skinning off for this addon. The facade gives the player's UI font (Settings > Look > Font,
-- applied by Skin.ApplyTextSize) and the accent colour and panel tone of the EllesmereUI skin (Themes.TintEllesmere),
-- read again whenever EllesmereUI's looks change live. Without EllesmereUI nothing here runs.
local A = AHLedger
local UI = A.UI
local E = {}
UI.Ellesmere = E

local facade

-- True once EllesmereUI handed over its facade.
function E.Loaded() return facade ~= nil end

-- Font file for the addon text: EllesmereUI's UI font while EllesmereUI is loaded and Settings > Look > Font picks it;
-- nil (the game's fonts) otherwise.
function E.FontPath()
  if not facade or not A.DB.ready or A.Settings.Font(UI.Settings()) ~= "ellesmere" then return nil end
  return (facade.GetFont())
end

-- Read EllesmereUI's looks again and re-skin what follows them. Before the first view is built there is nothing to
-- re-skin: Skin.Activate applies the font and the skin then.
local function refresh()
  local ar, ag, ab = facade.GetAccentColor()
  local pr, pg, pb = facade.GetPanelColor()
  UI.Themes.TintEllesmere(ar, ag, ab, pr, pg, pb)
  local S = UI.Skin
  if not S.activated then return end
  S.ApplyTextSize(S.textOffset)
  if S.theme.name == "ellesmere" then S.SetTheme("ellesmere") end
end

-- EllesmereUI's skin callback: keep the facade and follow it (Settings > Look gains the Font row and the skin).
function E.Attach(S)
  if facade then return end
  facade = S
  refresh()
  S.OnLooksChanged(refresh)
  UI.RefreshSettings()
end

A.Events.Register("PLAYER_LOGIN", function()
  if EllesmereUI and EllesmereUI.RegisterSkin then EllesmereUI.RegisterSkin(A.name, E.Attach) end
end)
