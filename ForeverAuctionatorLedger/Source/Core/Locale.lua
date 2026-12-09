-- The player's language (FAL-223). A.L maps English text to that text in the client's locale, and falls back to
-- the English itself when the locale has no translation for it. Keys are the English text, always one double-quoted
-- literal in the brackets, so tests/locales.lua finds every one. Each Source/Locales/<code>.lua calls A.AddLocale
-- once; only the file serving the client's locale fills the table.
local A = AHLedger

local function clientLocale()
  if type(GetLocale) ~= "function" then return "enUS" end
  local ok, loc = pcall(GetLocale)
  if ok and type(loc) == "string" and loc ~= "" then return loc end
  return "enUS"
end
A.LOCALE = clientLocale()

A.L = setmetatable({}, { __index = function(_, key) return key end })
-- English whatever the client: pass it where a text builder takes L, for what is exported or matched.
A.EN = setmetatable({}, { __index = function(_, key) return key end })

-- codes: the client locales one translation serves ({ "esES", "esMX" }); fill(L) sets each English key's text.
function A.AddLocale(codes, fill)
  for _, code in ipairs(codes) do
    if code == A.LOCALE then
      fill(A.L)
      return
    end
  end
end
