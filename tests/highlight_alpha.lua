-- Hover highlights stay subtle (FAL-484). In the client a texture has one alpha: SetAlpha on a highlight that was tinted
-- with SetVertexColor(1, 1, 1, 0.06) replaces the 0.06, so a Settings row turned into a solid white bar on mouseover and
-- hid its label. The playground models that, and every highlight a Settings page builds must be faint when a player hovers it.
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local say = print
dofile("playground/wow/load.lua")
local PG = PG
PG.boot({ seed = 1 })
local A = AHLedger
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1; say("FAIL: " .. msg) end end
local function tick(n) for _ = 1, n * 4 do PG.tick(0.25) end end

-- the alpha a highlight draws with: its colour's, or its vertex colour's (SetAlpha writes that one), times the region's
local function drawn(t)
  local a = t._color and t._color[4] or (select(4, t:GetVertexColor()))
  return a * (t._alpha or 1)
end

-- the model itself: SetAlpha on a vertex-tinted texture replaces the tint's alpha
local probe = CreateFrame("Frame"):CreateTexture()
probe:SetTexture("Interface\\Buttons\\WHITE8X8")
probe:SetVertexColor(1, 1, 1, 0.06)
probe:SetAlpha(1)
check(drawn(probe) == 1, "model: SetAlpha(1) replaces the vertex colour's alpha")
probe:SetVertexColor(1, 1, 1, 0.06)
check(drawn(probe) == 0.06, "model: SetVertexColor sets the alpha again")

-- the Settings page's check button, enabled and disabled
local S = A.UI.Skin
local host = CreateFrame("Frame", nil, UIParent)
local b = S.Check(host, "Setting", function() end, nil, 300, true)
tick(0.2)
check(drawn(b:GetHighlightTexture()) <= 0.2, "Check: an enabled Settings check draws a faint highlight, got " .. drawn(b:GetHighlightTexture()))
b:SetEnabled(false)
check(drawn(b:GetHighlightTexture()) == 0, "Check: a disabled check draws no highlight")
b:SetEnabled(true)
check(drawn(b:GetHighlightTexture()) <= 0.2, "Check: enabled again, a faint highlight, got " .. drawn(b:GetHighlightTexture()))

-- every highlight on every Settings page
for _, key in ipairs({ "general", "tooltips", "data", "modules" }) do pcall(A.UI.OpenSettings, key); tick(0.2) end
local n = 0
for _, f in ipairs(PG.frames) do
  local hl = f._hl
  if hl and hl._shown ~= false and PG.visible(f) and (hl._color or hl._file == "Interface\\Buttons\\WHITE8X8") then
    n = n + 1
    check(drawn(hl) <= 0.5, "a highlight draws at alpha " .. drawn(hl) .. " on a " .. tostring(f._cname) .. " " .. tostring(f._name or f.fs and f.fs.GetText and f.fs:GetText()))
  end
end
check(n > 5, "the Settings pages built highlights to check, got " .. n)
if failures > 0 then os.exit(1) end
say("highlight_alpha: ok (" .. n .. " highlights)")
