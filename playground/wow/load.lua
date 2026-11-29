-- Bootstrap: expects a global __read(path) -> source string or nil (paths relative to the repo root).
PG = PG or {}
PG.read = __read
function PG.runFile(path, ...)
  local src = PG.read(path)
  assert(src, "missing file " .. path)
  local fn, err = (loadstring or load)(src, "@" .. path)
  if not fn then error(err, 0) end
  return fn(...)
end
for line in PG.read("playground/wow/files.txt"):gmatch("[^\r\n]+") do PG.runFile(line) end
