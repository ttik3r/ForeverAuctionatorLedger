-- Text layout, draw list (flat array of primitives in z-order) and its JSON form.
local PG = PG
local rect = PG.rect

-- ## text measuring (the page installs __measure; headless uses the table below)
-- Advance widths, in thousandths of an em, of ASCII 32..126 in the playground's font (Palatino, the first of
-- app.js's FONT stack the browser has), measured once with canvas measureText at 1000px. The headless layout
-- then agrees with the browser to a few percent (kerning is the difference). A CJK ideograph, kana or full-width
-- form counts as a 1000-unit glyph (the zhCN/zhTW client fonts draw them an em wide); anything else as one
-- 500-unit glyph, except the few listed in WIDE.
-- FRIZ is a Palatino table scaled to cover Friz Quadrata, the font the client draws with (mixed case runs up to 8% wider).
local FRIZ = 1.08
local GLYPHS = {
  250, 278, 371, 606, 500, 840, 778, 208, 333, 333, 389, 606, 250, 333, 250, 606, 500, 500, 500,
  500, 500, 500, 500, 500, 500, 500, 250, 250, 606, 606, 606, 444, 747, 778, 611, 709, 774, 611,
  556, 763, 832, 337, 333, 726, 611, 946, 831, 786, 604, 786, 668, 525, 613, 778, 722, 1000, 667,
  667, 667, 333, 606, 333, 606, 500, 333, 500, 553, 444, 611, 479, 333, 556, 582, 291, 234, 556,
  291, 883, 582, 546, 601, 560, 395, 424, 326, 603, 565, 834, 516, 556, 500, 333, 606, 333, 606,
}
local WIDE = { ["·"] = 250, ["–"] = 500, ["—"] = 1000, ["…"] = 1000, ["×"] = 606, ["▲"] = 990, ["▼"] = 990, ["●"] = 604,
  ["›"] = 331, ["’"] = 278, ["≥"] = 549, ["≤"] = 549, ["→"] = 1000 }
-- The client's own widths (playground/wow/glyphs_client.lua, from FALProbe's `/ahlprobe glyphs` through
-- scripts/glyphs_from_probe.lua, FAL-192) replace the table above while the file exists: per measured font size, the
-- nearest size is used, and a glyph it lacks falls back to the Palatino table x FRIZ. Not scaled by FRIZ.
local client, clientSizes
local mcache, mcount = {}, 0 -- PG.measure's cache; a new glyph table empties it
function PG.setClientGlyphs(t)
  client, clientSizes = nil, nil
  mcache, mcount = {}, 0
  if type(t) == "table" and type(t.em) == "table" then
    client, clientSizes = t.em, {}
    for sz in pairs(client) do clientSizes[#clientSizes + 1] = sz end
    table.sort(clientSizes)
    if #clientSizes == 0 then client, clientSizes = nil, nil end
  end
end
local function clientRow(size)
  local best
  for _, sz in ipairs(clientSizes) do
    if not best or math.abs(sz - size) < math.abs(best - size) then best = sz end
  end
  return client[best]
end
do
  local src = PG.read and PG.read("playground/wow/glyphs_client.lua")
  local fn = src and (loadstring or load)(src, "@playground/wow/glyphs_client.lua")
  if fn then PG.setClientGlyphs(fn()) end
end

-- U+3000..U+9FFF (CJK punctuation, kana, ideographs: 3-byte UTF-8 with lead byte 227..233) and U+FF00..U+FF60
-- (full-width forms: lead byte 239, then 188, or 189 with a last byte up to 160) are an em wide, and a line can
-- break before or after each of them, as in the client. Cyrillic capitals (U+0400..U+042F) run about as wide as
-- Latin capitals, its small letters as Latin small letters.
local function cjkAt(s, i)
  local b1, b2, b3 = s:byte(i, i + 2)
  if not b3 then return false end
  return (b1 >= 227 and b1 <= 233) or (b1 == 239 and (b2 == 188 or (b2 == 189 and b3 <= 160)))
end
PG.cjkAt = cjkAt
local function otherWidth(ch)
  if #ch == 3 and cjkAt(ch, 1) then return 1000 end
  local b1, b2 = ch:byte(1, 2)
  if #ch == 2 and b1 == 208 and b2 <= 175 then return 690 end
  if #ch == 2 and (b1 == 208 or b1 == 209) then return 520 end
  return 500
end
local function estimate(s, size)
  local row = client and clientRow(size)
  local units, own = 0, 0 -- own: client widths, already real, so FRIZ does not apply
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    local b = #ch == 1 and ch:byte()
    local u = row and row[b or ch]
    if u then own = own + u
    else units = units + (b and GLYPHS[b - 31] or WIDE[ch] or otherWidth(ch)) end
  end
  return units * size * FRIZ / 1000 + own * size / 1000
end

function PG.measure(s, size)
  if s == "" then return 0 end
  local key = size .. "|" .. s
  local w = mcache[key]
  if w then return w end
  local f = rawget(_G, "__measure")
  if f then w = f(s, size)
  else w = estimate(s, size) end
  mcount = mcount + 1
  if mcount > 6000 then mcache, mcount = {}, 0 end
  mcache[key] = w
  return w
end

-- ## |c |r |T |t |H |h |n parsing
function PG.parseRuns(text)
  local runs, color, i, n, buf = {}, nil, 1, #text, {}
  local function flush() if #buf > 0 then runs[#runs + 1] = { s = table.concat(buf), c = color }; buf = {} end end
  while i <= n do
    local ch = text:sub(i, i)
    if ch == "|" then
      local nx = text:sub(i + 1, i + 1)
      if nx == "c" and text:match("^%x%x%x%x%x%x%x%x", i + 2) then flush(); color = text:sub(i + 4, i + 9); i = i + 10
      elseif nx == "r" then flush(); color = nil; i = i + 2
      elseif nx == "T" then
        local j = text:find("|t", i + 2, true)
        if j then
          flush()
          -- |Tpath:height:width:xOff:yOff:texW:texH:left:right:top:bottom|t (the crop in texture pixels)
          local f = {}
          for v in (text:sub(i + 2, j - 1) .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
          local tw, th, tc = tonumber(f[6]), tonumber(f[7])
          if tw and th and tw > 0 and th > 0 and tonumber(f[8]) and tonumber(f[9]) and tonumber(f[10]) and tonumber(f[11]) then
            tc = { f[8] / tw, f[9] / tw, f[10] / th, f[11] / th }
          end
          runs[#runs + 1] = { tex = f[1], h = tonumber(f[2]), w = tonumber(f[3]), tc = tc }
          i = j + 2
        else i = i + 2 end
      elseif nx == "H" then local j = text:find("|h", i + 2, true); i = j and j + 2 or i + 2
      elseif nx == "h" then i = i + 2
      elseif nx == "n" then flush(); runs[#runs + 1] = { nl = true }; i = i + 2
      elseif nx == "|" then buf[#buf + 1] = "|"; i = i + 2
      else buf[#buf + 1] = ch; i = i + 1 end
    elseif ch == "\n" then flush(); runs[#runs + 1] = { nl = true }; i = i + 1
    else
      local j = text:find("[|\n]", i) or (n + 1)
      buf[#buf + 1] = text:sub(i, j - 1); i = j
    end
  end
  flush()
  return runs
end

local function fsSize(fs) return fs._size or (fs._font and fs._font.size) or 12 end

local function truncate(line, boxW, size)
  local ell = PG.measure("...", size)
  local out, w = {}, 0
  for _, a in ipairs(line.atoms) do
    if w + a.tw <= boxW - ell then out[#out + 1] = a; w = w + a.w
    else
      if a.s then
        local s = ""
        for ch in a.s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
          if w + PG.measure(s .. ch, size) > boxW - ell then break end
          s = s .. ch
        end
        out[#out + 1] = { s = s .. "...", c = a.c, w = PG.measure(s .. "...", size), tw = PG.measure(s .. "...", size) }
        w = w + PG.measure(s .. "...", size)
      else
        out[#out + 1] = { s = "...", c = nil, w = ell, tw = ell }; w = w + ell
      end
      break
    end
  end
  line.atoms, line.w = out, w
end

function PG.textLayout(fs, boxW)
  local text, size = fs._text or "", fsSize(fs)
  local key = text .. "\1" .. (boxW and math.floor(boxW * 4) or "n") .. "\1" .. size .. (fs._wrap and "w" or "n") .. (fs._maxLines or 0)
  if fs._layKey == key then return fs._lay end
  local lineH = math.floor(size * 1.2 + 0.5)
  local lines, cur = {}, { atoms = {}, w = 0 }
  local function newline() lines[#lines + 1] = cur; cur = { atoms = {}, w = 0 } end
  for _, r in ipairs(PG.parseRuns(text)) do
    if r.nl then newline()
    elseif r.tex then
      local w = (r.w and r.w > 0) and r.w or size
      if fs._wrap and boxW and #cur.atoms > 1 and cur.w + w > boxW + 0.01 then
        -- an icon touching the word before it (no space between) wraps together with that word
        local last = cur.atoms[#cur.atoms]
        if last.s and last.w == last.tw then
          cur.atoms[#cur.atoms] = nil
          cur.w = cur.w - last.w
          newline()
          cur.atoms[1], cur.w = last, last.w
        end
      end
      cur.atoms[#cur.atoms + 1] = { tex = r.tex, tc = r.tc, w = w, tw = w, h = (r.h and r.h > 0) and r.h or size }
      cur.w = cur.w + w
    else
      local s, pos = r.s, 1
      while pos <= #s do
        -- a token: spaces, then one CJK character or a run up to the next space or CJK character, then spaces
        local _, e = s:find("^%s*", pos)
        local i = e + 1
        if cjkAt(s, i) then i = i + 3
        else
          while i <= #s and not s:find("^%s", i) and not cjkAt(s, i) do i = i + 1 end
        end
        local _, b = s:find("^%s*", i)
        if b < pos then break end
        local tok = s:sub(pos, b)
        local atom = { s = tok, c = r.c, w = PG.measure(tok, size) }
        atom.tw = PG.measure((tok:gsub("%s+$", "")), size)
        if fs._wrap and boxW and #cur.atoms > 0 and cur.w + atom.tw > boxW + 0.01 then newline() end
        cur.atoms[#cur.atoms + 1] = atom
        cur.w = cur.w + atom.w
        pos = b + 1
      end
    end
  end
  lines[#lines + 1] = cur
  if text == "" then lines = { { atoms = {}, w = 0 } } end
  for _, ln in ipairs(lines) do
    local last = ln.atoms[#ln.atoms]
    if last then ln.w = ln.w - (last.w - last.tw) end
  end
  local cut = fs._maxLines and fs._maxLines > 0 and #lines > fs._maxLines
  if cut then
    for i = #lines, fs._maxLines + 1, -1 do lines[i] = nil end
    local l = lines[#lines]; l.atoms[#l.atoms + 1] = { s = "...", w = PG.measure("...", size), tw = PG.measure("...", size) }
  end
  local maxW = 0
  for _, ln in ipairs(lines) do
    if boxW and not fs._wrap and ln.w > boxW + 0.01 then truncate(ln, boxW, size); cut = true end
    maxW = math.max(maxW, ln.w)
  end
  local lay = { lines = lines, w = maxW, h = #lines * lineH, lineH = lineH, size = size, cut = cut }
  fs._layKey, fs._lay = key, lay
  return lay
end

-- ## draw list
local function hex(c) return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) end

-- Item icons set by file data id show as the real icon when data/icons.lua knows its name.
local function iconPath(file)
  local fid = tostring(file):match("^fileid:(%d+)$")
  local name = fid and PG.iconFile and PG.iconFile[tonumber(fid)]
  return name and ("Interface\\Icons\\" .. name) or file
end

local function texStyle(t)
  local f = t._file or ""
  local fl = f:lower()
  if t._atlas then
    if t._atlas:find("favorite") or t._atlas:find("Favorite") then return "star" end
    if t._atlas == "PG_CIRCLE" then return "circle" end
    if t._atlas == "PG_RING" then return "ringframe" end
    return "ph"
  end
  if fl == "" then return "ph" end
  if fl:find("white8x8", 1, true) then return "solid" end
  -- tiled Blizzard backgrounds: drawn as dark slate noise
  if fl:find("ui%-background%-rock") or fl:find("ui%-background%-marble") or fl:find("dialogbox%-background") then return "slate" end
  if fl:find("media\\cog", 1, true) then return "cog" end
  if fl:find("media\\goblinomicssanta", 1, true) then return "goblinsanta" end
  if fl:find("media\\goblinomics", 1, true) then return "goblinomics" end
  if fl:find("media\\goblinring", 1, true) then return "goblinring" end
  if fl:find("media\\paperplane", 1, true) then return "paperplane" end
  if fl:find("media\\reset", 1, true) then return "reset" end
  if fl:find("ui%-chaticon%-scrolldown") then return "arrowdown" end
  if fl:find("tempportraitalphamask", 1, true) then return "disc" end
  if fl:find("minimap\\tracking\\", 1, true) then return "tracking" end
  if fl:find("spellbook\\spellbook-skilllinetab", 1, true) then return "tex" end
  if fl:find("inv_misc_coin", 1, true) then return "coin" end
  if fl:find("sortarrow", 1, true) then return "arrow" end
  if fl:find("plusbutton", 1, true) then return "plus" end
  if fl:find("minusbutton", 1, true) then return "minus" end
  if fl:find("checkbox%-check") then return "check" end
  if fl:find("trackingborder", 1, true) then return "ring" end
  if fl:find("searchbox%-icon") then return "magnifier" end
  if fl:find("ui%-chaticon%-chat") then return "chat" end
  if fl:find("zoombutton%-highlight") then return "glow" end
  if fl:find("fileid:", 1, true) or fl:find("interface\\icons", 1, true) then return "icon" end
  return "ph"
end

local function btnColor(b, kind)
  local en, hov, prs = b._enabled ~= false, PG.hover == b, PG.pressed == b and PG.hover == b
  if kind == "btn" then
    if not en then return { 0.14, 0.12, 0.12 } end
    if prs then return { 0.24, 0.05, 0.04 } end
    if hov then return { 0.5, 0.13, 0.1 } end
    return { 0.4, 0.1, 0.08 }
  elseif kind == "tab" then
    if b._selected then return { 0.27, 0.2, 0.09 } end
    if hov then return { 0.16, 0.12, 0.08 } end
    return { 0.09, 0.07, 0.06 }
  else -- close
    if hov then return { 0.75, 0.15, 0.12 } end
    return { 0.55, 0.09, 0.08 }
  end
end

local function intersect(a, b)
  if not a then return b end
  if not b then return a end
  local l, bt = math.max(a[1], b[1]), math.max(a[2], b[2])
  local r, t = math.min(a[1] + a[3], b[1] + b[3]), math.min(a[2] + a[4], b[2] + b[4])
  return { l, bt, math.max(0, r - l), math.max(0, t - bt) }
end

local function scr(clip)  -- WoW clip rect -> screen rect
  if not clip then return nil end
  return { clip[1], PG.SH - (clip[2] + clip[4]), clip[3], clip[4] }
end

function PG.drawList(withOwners) -- the layout smoke tests request the source region of each primitive
  local out, n = {}, 0
  local SH = PG.SH
  local function add(sk, lv, ly, sub, prim, owner)
    n = n + 1
    if withOwners then prim.o = owner end
    out[#out + 1] = { sk, lv, ly, sub, n, prim }
  end

  local function emitText(f, fs, sk, lv, a, clip)
    if not fs._shown or fs._text == "" then return end
    local l, b, w, h = rect(fs)
    if not l then return end
    local lay = PG.textLayout(fs, w)
    local col = fs._color
    if not col and fs._font then col = { fs._font.r, fs._font.g, fs._font.b, 1 } end
    col = col or { 1, 1, 1, 1 }
    local par = fs._parent
    if par and par._cname == "Button" or par and par._cname == "DropdownButton" then
      if par._enabled == false then col = { 0.5, 0.5, 0.5, 1 }
      elseif par._tabbg_owner or par._selected then col = { 1, 1, 1, 1 } end
    end
    local ca = a * (col[4] or 1) * (fs._alpha or 1)
    local top = b + h
    local ty = top
    if lay.h < h - 0.5 then
      if fs._justV == "MIDDLE" then ty = top - (h - lay.h) / 2 elseif fs._justV == "BOTTOM" then ty = top - (h - lay.h) end
    end
    local sz, lh = lay.size, lay.lineH
    for i, ln in ipairs(lay.lines) do
      local x = l
      if fs._justH == "CENTER" then x = l + (w - ln.w) / 2 elseif fs._justH == "RIGHT" then x = l + w - ln.w end
      local ycen = SH - (ty - (i - 1) * lh - lh / 2)
      local x0 = x
      for _, at in ipairs(ln.atoms) do
        if at.tex then
          add(sk, lv, 4, 99, { k = "i", s = at.tex, tc = at.tc, x = x, y = ycen - at.h / 2, w = at.w, h = at.h, a = ca, clip = scr(clip) }, fs)
        elseif at.s ~= "" then
          add(sk, lv, 4, 99, { k = "t", s = at.s, x = x, y = ycen, c = at.c or hex(col), a = ca, sz = sz, clip = scr(clip) }, fs)
        end
        x = x + at.w
      end
      if f._pgCursorFS == fs and i == #lay.lines then fs._cx, fs._cy = x0 + ln.w, ycen end
    end
  end

  local function emitTexture(f, t, sk, lv, a, clip)
    local l, b, w, h = rect(t)
    if not l or w <= 0 or h <= 0 then return end
    local layer = t._layer
    local btn = (f._cname == "Button" or f._cname == "DropdownButton") and f or nil
    if layer == "HIGHLIGHT" then
      if not (btn and btn._enabled ~= false and (PG.hover == btn or btn._locked)) and not (not btn and PG.hover == f) then return end
    end
    if t._state == "pushed" and not (btn and PG.pressed == btn) then return end
    if t._state == "disabled" and not (btn and btn._enabled == false) then return end
    if t._state == "checked" and not (btn and btn._checked) then return end
    local prim = { k = "r", x = l, y = SH - (b + h), w = w, h = h, clip = scr(clip) }
    local ta = a * (t._alpha or 1)
    if t._grad then
      local lo, hi = t._grad[1], t._grad[2]
      prim.k, prim.c, prim.c2 = "g", hex({ lo.r, lo.g, lo.b }), hex({ hi.r, hi.g, hi.b })
      prim.a, prim.a2 = ta * (lo.a or 1), ta * (hi.a or 1)
      if t._gradV then prim.v = true end -- vertical: lo at the bottom, hi at the top
    elseif t._btnbg then local c = t._desat and { 0.14, 0.12, 0.12 } or btnColor(f, "btn"); prim.c, prim.a = hex(c), ta -- desaturated: grey
    elseif t._tabbg then local c = btnColor(f, "tab"); prim.c, prim.a = hex(c), ta
    elseif t._closebg then local c = btnColor(f, "close"); prim.c, prim.a = hex(c), ta
    elseif t._color then prim.c, prim.a = hex(t._color), ta * t._color[4]
    else
      local style = texStyle(t)
      local vc = t._vc or { 1, 1, 1, 1 }
      prim.c, prim.a = hex(vc), ta * vc[4]
      if style ~= "solid" then prim.k, prim.s = "x", style end
      if style == "icon" then prim.id, prim.tc = iconPath(t._file), t._tc
      elseif style == "slate" or style == "tracking" or style == "tex" then prim.f = t._file end
      if t._flipY then prim.flip = true end
    end
    if prim.k == "g" then prim.add = t._add or nil end
    if t._add or layer == "HIGHLIGHT" and t._add ~= false then prim.add = true end
    if t._rot and t._rot ~= 0 then prim.rot = -t._rot end
    add(sk, lv, PG.LAYER[layer], t._sub or 0, prim, t)
  end

  local function emitLine(f, t, sk, lv, a, clip)
    local function pos(p)
      if not p then return end
      local rel = p.rel or f
      local rl, rb, rw, rh = rect(rel)
      if not rl then return end
      local an = PG.ANCHOR[p.point]
      return rl + an[1] * rw + p.x, rb + an[2] * rh + p.y
    end
    local x1, y1 = pos(t._sp)
    local x2, y2 = pos(t._ep)
    if not (x1 and x2) then return end
    local c = t._color or { 1, 1, 1, 1 }
    add(sk, lv, PG.LAYER[t._layer], t._sub or 0, { k = "l", x1 = x1, y1 = SH - y1, x2 = x2, y2 = SH - y2,
      th = t._thick or 1, c = hex(c), a = a * c[4] * (t._alpha or 1), add = t._add or nil, clip = scr(clip) })
  end

  local function walk(f, inh, alpha, clip)
    if not f._shown then return end
    local strata = f._strata or inh
    local sk = PG.STRATA[strata] or 3
    local a = alpha * (f._alpha or 1)
    if f._clip then
      local l, b, w, h = rect(f)
      if not l then return end
      clip = intersect(clip, { l, b, w, h })
    end
    if f._cname == "EditBox" then f._pgCursorFS = f._fs end
    for _, r in ipairs(f._regions) do
      if r._shown then
        if r._ctype == "FontString" then emitText(f, r, sk, f._level or 0, a, clip)
        elseif r._ctype == "Line" then emitLine(f, r, sk, f._level or 0, a, clip)
        else emitTexture(f, r, sk, f._level or 0, a, clip) end
      end
    end
    if f._cname == "EditBox" and PG.focus == f then
      local fs = f._fs
      local l, b, w, h = rect(fs)
      if l then
        if f._hl and f._text ~= "" then
          local lay = PG.textLayout(fs, w)
          add(sk, f._level or 0, 3, 50, { k = "r", x = l, y = SH - (b + h / 2 + lay.lineH / 2), w = lay.w, h = lay.lineH, c = "3366cc", a = 0.5 * a, clip = scr(clip) })
        end
        if math.floor(PG.clock * 2) % 2 == 0 then
          local cx, cy = fs._cx, fs._cy
          if f._text == "" or not cx then cx, cy = l, SH - (b + h / 2) end
          add(sk, f._level or 0, 4, 100, { k = "r", x = cx + 1, y = cy - 7, w = 1, h = 14, c = "ffffff", a = a, clip = scr(clip) })
        end
      end
    end
    for _, c in ipairs(f._children) do walk(c, strata, a, clip) end
  end
  walk(UIParent, "MEDIUM", 1, nil)
  table.sort(out, function(p, q)
    for i = 1, 5 do if p[i] ~= q[i] then return p[i] < q[i] end end
    return false
  end)
  local list = {}
  for i, e in ipairs(out) do list[i] = e[6] end
  return list
end

-- ## JSON
local esc = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function enc(v, buf)
  local t = type(v)
  if t == "number" then
    if v == math.floor(v) then buf[#buf + 1] = string.format("%d", v) else buf[#buf + 1] = string.format("%.2f", v) end
  elseif t == "string" then buf[#buf + 1] = '"' .. v:gsub('[%c"\\]', function(c) return esc[c] or string.format("\\u%04x", c:byte()) end) .. '"'
  elseif t == "boolean" then buf[#buf + 1] = tostring(v)
  elseif t == "table" then
    if #v > 0 or next(v) == nil then
      buf[#buf + 1] = "["
      for i, x in ipairs(v) do if i > 1 then buf[#buf + 1] = "," end; enc(x, buf) end
      buf[#buf + 1] = "]"
    else
      buf[#buf + 1] = "{"
      local first = true
      for k, x in pairs(v) do
        if not first then buf[#buf + 1] = "," end
        first = false
        buf[#buf + 1] = '"' .. k .. '":'
        enc(x, buf)
      end
      buf[#buf + 1] = "}"
    end
  else buf[#buf + 1] = "null" end
end
function PG.json(v) local b = {}; enc(v, b); return table.concat(b) end

-- Called by the page every animation frame: tick, then the draw list as JSON when something changed.
PG.lastRendered = -1
function PG.frame(dt, force)
  PG.tick(dt)
  if PG.focus and math.floor(PG.clock * 2) ~= PG.blink then PG.blink = math.floor(PG.clock * 2); PG.touch() end
  if not force and PG.version == PG.lastRendered then return nil end
  PG.lastRendered = PG.version
  return PG.json(PG.drawList())
end
