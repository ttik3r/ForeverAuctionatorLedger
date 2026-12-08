-- Adapter for EllesmereUI, through its public Skinning API (SKINNING_API.md in EllesmereGaming/EllesmereUI). At login the
-- addon registers with EllesmereUI.RegisterSkin; EllesmereUI calls back with its facade, at login or later, unless its
-- player turned third-party skinning off for this addon. The facade gives the player's UI font (Settings > Look > Font,
-- applied by Skin.ApplyTextSize) and the accent colour and panel tone of the EllesmereUI skin (Themes.TintEllesmere),
-- read again whenever EllesmereUI's looks change live. Each getter runs under pcall with type checks: a bad answer
-- counts as none (the game font, EllesmereUI's default colours). Without EllesmereUI nothing here runs.
local A = AHLedger
local E = {}
A.Ellesmere = E

local facade, fontPath

-- True once EllesmereUI handed over its facade.
function E.Loaded() return facade ~= nil end

-- Font file for the addon text: EllesmereUI's UI font while EllesmereUI is loaded and Settings > Look > Font picks it;
-- nil (the game's fonts) otherwise.
function E.FontPath()
  if not fontPath or not A.DB.ready or A.Settings.Font(A.UI.Settings()) ~= "ellesmere" then return nil end
  return fontPath
end

-- The skin to draw for a saved one: the EllesmereUI skin needs EllesmereUI, the default stands in without it (the
-- saved choice stays).
function E.SkinName(name)
  if name == "ellesmere" and not facade then return A.DB.DEFAULT_SKIN end
  return name
end

local function get(fn) -- a facade getter's answers, nothing when it is missing or throws
  if type(fn) ~= "function" then return end
  local ok, a, b, c = pcall(fn)
  if ok then return a, b, c end
end

local function rgb(fn)
  local r, g, b = get(fn)
  if type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
end

-- Read EllesmereUI's looks into fontPath and the EllesmereUI skin's tokens.
local function read(f)
  local path = get(f.GetFont)
  fontPath = type(path) == "string" and path ~= "" and path or nil
  local ar, ag, ab = rgb(f.GetAccentColor)
  local pr, pg, pb = rgb(f.GetPanelColor)
  A.UI.Themes.TintEllesmere(ar, ag, ab, pr, pg, pb)
end

-- Re-skin what follows EllesmereUI: the fonts when their file changed, the EllesmereUI skin when it is the saved one.
-- Before the first view is built there is nothing to re-skin: Skin.Activate applies the font and the skin then.
local function apply(fontChanged)
  local S = A.UI.Skin
  if not S.activated or not A.DB.ready then return end
  if fontChanged then S.ApplyTextSize(S.textOffset) end
  if A.UI.Settings().skin == "ellesmere" then S.SetTheme("ellesmere") end
end

local function looksChanged()
  local old = fontPath
  read(facade)
  apply(fontPath ~= old)
end

-- EllesmereUI's skin callback: keep the facade and follow it (Settings > Look gains the Font row and the skin).
function E.Attach(f)
  if facade or type(f) ~= "table" then return end
  read(f)
  facade = f
  apply(true)
  if type(f.OnLooksChanged) == "function" then pcall(f.OnLooksChanged, looksChanged) end
  A.UI.RefreshSettings()
end

A.Events.Register("PLAYER_LOGIN", function()
  if type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function" then
    pcall(EllesmereUI.RegisterSkin, A.name, E.Attach)
  end
end)
