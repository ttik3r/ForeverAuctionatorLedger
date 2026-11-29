-- Shared UI helpers: shared filter state, dropdown factory, error logging.
local A = AHLedger
local UI = {}
A.UI = UI

UI.state = { char = nil }   -- shared by every view; range lives in settings

local logged = {}
function UI.LogOnce(key, msg)
  if logged[key] then return end
  logged[key] = true
  A.Print(msg)
end

function UI.Settings()
  local db = A.DB.Get()
  db.settings = db.settings or {}
  return db.settings
end

function UI.Range()
  return UI.Settings().range or "all"
end

function UI.SetRange(key) UI.Settings().range = key end

-- Dropdown with Update(). opts: width, items() -> { {value=, text=}, ... },
-- get() -> current value, set(value).
-- Uses the modern DropdownButton + MenuUtil when present, else UIDropDownMenu.
local counter = 0
function UI.CreateDropdown(parent, opts)
  local dd = {}
  local ok, frame = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  if ok and frame and frame.SetupMenu then
    dd.frame = frame
    frame:SetWidth(opts.width)
    frame:SetupMenu(function(_, root)
      for _, it in ipairs(opts.items()) do
        root:CreateRadio(it.text,
          function() return opts.get() == it.value end,
          function() opts.set(it.value) end)
      end
    end)
    function dd.Update() frame:GenerateMenu() end
    return dd
  end

  counter = counter + 1
  frame = CreateFrame("Frame", "AHLedgerDropDown" .. counter, parent, "UIDropDownMenuTemplate")
  dd.frame = frame
  UIDropDownMenu_SetWidth(frame, opts.width - 30)
  UIDropDownMenu_Initialize(frame, function()
    for _, it in ipairs(opts.items()) do
      local info = UIDropDownMenu_CreateInfo()
      info.text = it.text
      info.checked = opts.get() == it.value
      info.func = function() opts.set(it.value) end
      UIDropDownMenu_AddButton(info)
    end
  end)
  function dd.Update()
    local cur = opts.get()
    for _, it in ipairs(opts.items()) do
      if it.value == cur then UIDropDownMenu_SetText(frame, it.text) end
    end
  end
  return dd
end
