-- Tiny callback hub: recorders call A.Data.Changed() after touching records,
-- views subscribe to refresh.
local A = AHLedger
local D = {}
A.Data = D

local listeners = {}

function D.Subscribe(fn) table.insert(listeners, fn) end

function D.Changed()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok and A.debug then print("|cffff5555AHLedger view error:|r " .. tostring(err)) end
  end
end
