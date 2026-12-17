// Playground host: runs the WoW UI mock + addon in wasmoon (Lua 5.4) and paints the draw list on a canvas.
const WASM = 'https://cdn.jsdelivr.net/npm/wasmoon@1.16.0/dist/glue.wasm';
const ADDON = 'ForeverAuctionatorLedger';
const W = 1280, H = 800, SCALE = 2;
const FONT = '"Friz Quadrata TT", "Palatino Linotype", "Book Antiqua", Palatino, Georgia, serif';

const $ = (id) => document.getElementById(id);
const canvas = $('screen');
const ctx = canvas.getContext('2d');
const mctx = document.createElement('canvas').getContext('2d');
const params = new URLSearchParams(location.search);
// ?data=real: the player's own saves (playground/data/real/, git-ignored; scripts/fetch-saves.sh) instead of generated data
// ?addons=Auctionator: other add-ons run next to the ledger (playground/addons/, git-ignored links; scripts/link-addons.sh)
const state = { seed: Number(localStorage.getItem('pg.seed')) || 1, mode: 'standalone', lua: null, fns: null, errors: 0, warns: 0,
  wantReal: params.get('data') === 'real', real: false, addons: params.get('addons') || '', running: '' };

// ---------- text measuring (called from Lua) ----------
function measure(s, size) { mctx.font = `${size}px ${FONT}`; return mctx.measureText(s).width; }

// ---------- panes ----------
const esc = (s) => String(s).replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));
function wowToHtml(text) {
  let out = '', open = false;
  const re = /\|c([0-9a-fA-F]{8})|\|r|\|T([^|]*)\|t|\|H[^|]*\|h|\|h|\|n|([^|]+|\|)/g;
  let m;
  while ((m = re.exec(text))) {
    if (m[1]) { if (open) out += '</span>'; out += `<span style="color:#${m[1].slice(2)}">`; open = true; }
    else if (m[0] === '|r') { if (open) out += '</span>'; open = false; }
    else if (m[2] !== undefined) { const p = m[2].toLowerCase(); out += p.includes('gold') ? '<span style="color:#f0c030">●</span>' : p.includes('silver') ? '<span style="color:#c8c8d0">●</span>' : '<span style="color:#c87840">●</span>'; }
    else if (m[0] === '|n') out += '<br>';
    else if (m[3] !== undefined) out += esc(m[3]);
  }
  return out + (open ? '</span>' : '');
}
function addChat(text) {
  const c = $('chat');
  const stick = c.scrollTop + c.clientHeight >= c.scrollHeight - 8;
  const d = document.createElement('div');
  d.innerHTML = wowToHtml(text);
  c.appendChild(d);
  if (stick) c.scrollTop = c.scrollHeight;
}
function addError(msg, tb) {
  state.errors++;
  const p = $('errors');
  if (state.errors === 1) p.innerHTML = '';
  const d = document.createElement('div');
  d.className = 'err';
  d.innerHTML = `${esc(msg)}<details><summary>traceback</summary>${esc(tb || '')}</details>`;
  p.appendChild(d);
  $('errCount').textContent = state.errors;
}
function addWarn(key) {
  state.warns++;
  const p = $('warns');
  if (state.warns === 1) p.innerHTML = '';
  const d = document.createElement('div');
  d.className = 'warn';
  d.textContent = key;
  p.appendChild(d);
  $('warnCount').textContent = state.warns;
}
function resetPanes() {
  state.errors = state.warns = 0;
  $('errors').innerHTML = $('warns').innerHTML = '<span class="none">none</span>';
  $('errCount').textContent = $('warnCount').textContent = '';
  $('chat').innerHTML = '';
}
function emit(kind, a, b) {
  if (kind === 'chat') addChat(a);
  else if (kind === 'error') addError(a, b);
  else if (kind === 'warn') addWarn(a);
}

// ---------- loading ----------
async function fetchText(path) {
  try {
    const r = await fetch('../' + path + '?t=' + Date.now(), { cache: 'no-store' });
    return r.ok ? await r.text() : null;
  } catch { return null; }
}
async function loadFiles() {
  const files = new Map();
  const get = async (p) => files.set(p, await fetchText(p));
  await Promise.all(['playground/wow/load.lua', 'playground/wow/files.txt', `${ADDON}/${ADDON}.toc`].map(get));
  const lines = (t) => (t || '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  const mock = lines(files.get('playground/wow/files.txt'));
  const addon = lines(files.get(`${ADDON}/${ADDON}.toc`)).filter((l) => !l.startsWith('##')).map((l) => `${ADDON}/${l.replace(/\\/g, '/')}`);
  await Promise.all([...mock, ...addon].map(get));
  return files;
}
// The save files as bytes (Auctionator.lua holds binary strings, so not text). Returns { files: Map(name -> Uint8Array) }, or
// { missing: reason } when the ledger or the price database is not there.
const REAL_FILES = ['ForeverAuctionatorLedger.lua', 'Auctionator.lua', 'Journalator.lua', 'Journalator_Statistics.lua'];
const REAL_REQUIRED = ['ForeverAuctionatorLedger.lua', 'Auctionator.lua'];
async function fetchReal() {
  const files = new Map();
  await Promise.all(REAL_FILES.map(async (n) => {
    try {
      const r = await fetch(`../playground/data/real/${n}?t=${Date.now()}`, { cache: 'no-store' });
      if (r.ok) files.set(n, new Uint8Array(await r.arrayBuffer()));
    } catch { /* missing */ }
  }));
  const absent = REAL_REQUIRED.filter((n) => !files.has(n));
  if (absent.length) return { missing: `playground/data/real/ has no ${absent.join(' or ')}` };
  return { files };
}
function notice(text) {
  const n = $('notice');
  n.textContent = text || '';
  n.hidden = !text;
}

// The seed label and Randomize follow what is loaded: real data has no seed.
function showDataSource() {
  $('seed').textContent = state.real ? 'real data' : 'seed ' + state.seed;
  $('randomize').disabled = state.real;
  $('randomize').title = state.real ? 'Real data has no seed; open the playground without ?data=real for generated data' : '';
}

let factory = null;
async function start() {
  $('status').textContent = 'Loading files...';
  resetPanes();
  notice('');
  const files = await loadFiles();
  state.real = false;
  let real = null;
  if (state.wantReal) {
    $('status').textContent = 'Loading real saves...';
    real = await fetchReal();
    if (real.missing) {
      notice(`${real.missing}. Run scripts/fetch-saves.sh to copy your saves from the PC, or scripts/fetch-saves.sh --link if you already have a snapshot. Showing generated data.`);
      real = null;
    } else state.real = true;
  }
  showDataSource();
  if (state.lua) { try { state.lua.global.close(); } catch {} }
  factory = factory || new window.wasmoon.LuaFactory(WASM);
  if (real) for (const [n, bytes] of real.files) await factory.mountFile('/real/' + n, bytes);
  const lua = await factory.createEngine();
  state.lua = lua;
  lua.global.set('__read', (p) => files.get(p) ?? undefined);
  lua.global.set('__emit', (...a) => emit(...a));
  lua.global.set('__measure', measure);
  if (params.get("locale")) lua.global.set("__locale", params.get("locale"));
  if (params.get("alts")) lua.global.set("__alts", Number(params.get("alts")));
  try {
    await lua.doString(files.get('playground/wow/load.lua'));
    // The add-ons' files: the Lua side walks their .toc and XML includes and names what it still lacks, until nothing new.
    if (state.addons) {
      $('status').textContent = 'Loading add-ons...';
      const needs = lua.global.get('pg_addon_needs'), tried = new Set();
      for (;;) {
        const need = (needs(state.addons) || '').split('\n').filter((p) => p && !tried.has(p));
        if (!need.length) break;
        need.forEach((p) => tried.add(p));
        await Promise.all(need.map(async (p) => files.set(p, await fetchText(p))));
      }
    }
    const g = (n) => lua.global.get(n);
    state.fns = { frame: g('pg_frame'), move: g('pg_mouse_move'), down: g('pg_mouse_down'), up: g('pg_mouse_up'), wheel: g('pg_wheel'),
      char: g('pg_char'), key: g('pg_key'), slash: g('pg_slash'), mode: g('pg_mode'), scan: g('pg_scan'), boot: g('pg_boot'), cursor: g('pg_cursor') };
    // wasmoon 1.16's doString leaves each value a chunk returns on the main thread's stack and never grows that stack:
    // some 50 calls that return a value overrun it and wreck the Lua state ("A value of type '0' was pushed but it is not
    // callable", FAL-352). Scripted checks call doString many times, so it runs the chunk through a global function
    // instead, the balanced path the input handlers use. It still returns a promise of the chunk's first value.
    const evalChunk = g('pg_eval');
    lua.doString = async (code) => evalChunk(code);
    state.fns.boot(state.seed, state.mode, params.get("skin") || undefined, state.real, state.addons);
    const realError = lua.global.get('pg_real_error')();
    if (realError) { state.real = false; showDataSource(); notice(`Real data not loaded: ${realError}. Showing generated data.`); }
    state.running = await lua.doString('local t = {} for n in pairs(PG.withAddon) do t[#t + 1] = n end table.sort(t) return table.concat(t, ", ")');
    if (state.addons && !state.running) notice(`None of ${state.addons} is in playground/addons/. Run scripts/link-addons.sh to link it from your WoW install.`);
    const extra = state.running ? ` + ${state.running}` : '';
    $('status').textContent = state.real ? `Running (Lua 5.4, real data${extra}).` : `Running (Lua 5.4, seed ${state.seed}${extra}).`;
  } catch (e) {
    addError('Failed to start: ' + (e && e.message || e), e && e.stack);
    $('status').textContent = 'Startup failed, see errors.';
  }
  force = true;
}
let force = true;

// ---------- drawing ----------
function drawStar(x, y, w, h) {
  const cx = x + w / 2, cy = y + h / 2, R = Math.min(w, h) / 2, r = R * 0.45;
  ctx.beginPath();
  for (let i = 0; i < 10; i++) { const a = -Math.PI / 2 + i * Math.PI / 5, rad = i % 2 ? r : R; ctx.lineTo(cx + Math.cos(a) * rad, cy + Math.sin(a) * rad); }
  ctx.closePath(); ctx.fill();
}
function hashStr(str) { let h = 7; for (let i = 0; i < str.length; i++) h = (h * 31 + str.charCodeAt(i)) >>> 0; return h; }
// Optional real art, downloaded by playground/fetch_art.py into playground/art/ (git-ignored). Until an image has
// loaded (or when it is missing) the stand-ins below draw instead.
const art = new Map();
function getArt(url) {
  if (!art.has(url)) {
    art.set(url, null);
    const img = new Image();
    img.onload = () => { art.set(url, img); force = true; };
    img.src = url;
  }
  return art.get(url);
}
const tintCache = {};
function tinted(url, c) { // the image multiplied by the vertex colour hex c, alpha kept; null while unavailable
  const img = getArt(url);
  if (!img) return null;
  const key = url + c;
  let cv = tintCache[key];
  if (!cv) {
    cv = tintCache[key] = document.createElement('canvas');
    cv.width = img.width; cv.height = img.height;
    const g = cv.getContext('2d');
    g.drawImage(img, 0, 0);
    g.globalCompositeOperation = 'multiply'; g.fillStyle = '#' + c; g.fillRect(0, 0, cv.width, cv.height);
    g.globalCompositeOperation = 'destination-in'; g.drawImage(img, 0, 0);
  }
  return cv;
}
const texKey = (f) => f.toLowerCase().replace(/^interface[\\/]+/, '').replace(/\\/g, '/');
// Item icon: art/icons/<name>.jpg, cropped by SetTexCoord; else a rounded gradient tile whose hue comes from the file id.
function drawItemIcon(p) {
  const { x, y, w, h } = p, id = String(p.id || '');
  const m = id.match(/interface\\icons\\([^\\]+)$/i), img = m && getArt(`art/icons/${m[1].toLowerCase()}.jpg`);
  if (img) {
    const [l, r, t, b] = p.tc || [0, 1, 0, 1];
    ctx.drawImage(img, l * img.width, t * img.height, (r - l) * img.width, (b - t) * img.height, x, y, w, h);
    return;
  }
  if (id.toLowerCase().includes('questionmark')) {
    ctx.fillStyle = '#2a2d36'; ctx.fillRect(x, y, w, h);
    ctx.fillStyle = '#c9a548'; ctx.font = `bold ${Math.round(h * 0.7)}px sans-serif`; ctx.textAlign = 'center';
    ctx.fillText('?', x + w / 2, y + h / 2 + 1); ctx.textAlign = 'start'; return;
  }
  const hue = hashStr(id) % 360;
  const g = ctx.createLinearGradient(x, y, x + w, y + h);
  g.addColorStop(0, `hsl(${hue},55%,52%)`); g.addColorStop(1, `hsl(${(hue + 40) % 360},60%,28%)`);
  ctx.fillStyle = g; ctx.fillRect(x, y, w, h);
  ctx.fillStyle = 'rgba(255,255,255,.22)'; ctx.fillRect(x, y, w, Math.max(1, h * 0.28));
}
// Tiled Blizzard backgrounds: the real texture (art/tex/...) multiplied by the vertex colour, else the noise stand-in.
const slatePatterns = {};
function drawSlate(p) {
  const url = p.f && `art/tex/${texKey(p.f)}.png`, cv = url && tinted(url, p.c);
  if (!cv) return drawSlateStandIn(p);
  const key = url + p.c;
  ctx.fillStyle = slatePatterns[key] || (slatePatterns[key] = ctx.createPattern(cv, 'repeat'));
  ctx.fillRect(p.x, p.y, p.w, p.h);
}
// Stand-in for Blizzard's tiled rock backgrounds: 128px grey-brown noise multiplied by the vertex colour.
const slateTiles = {};
function drawSlateStandIn(p) {
  const key = p.c;
  let pat = slateTiles[key];
  if (!pat) {
    const c = document.createElement('canvas'); c.width = c.height = 128;
    const g = c.getContext('2d'), img = g.createImageData(128, 128);
    const r = parseInt(key.slice(0, 2), 16) / 255, gg = parseInt(key.slice(2, 4), 16) / 255, b = parseInt(key.slice(4, 6), 16) / 255;
    let seed = 12345;
    for (let i = 0; i < 128 * 128; i++) {
      seed = (seed * 1664525 + 1013904223) >>> 0;
      const n = 70 + (seed >>> 24) / 255 * 90; // 70..160
      img.data[i * 4] = n * 1.05 * r; img.data[i * 4 + 1] = n * 0.97 * gg; img.data[i * 4 + 2] = n * 0.88 * b; img.data[i * 4 + 3] = 255;
    }
    g.putImageData(img, 0, 0);
    pat = slateTiles[key] = ctx.createPattern(c, 'repeat');
  }
  ctx.fillStyle = pat; ctx.fillRect(p.x, p.y, p.w, p.h);
}
// Styles drawn from a real image (texture path -> style in texStyle, wow/render.lua; style -> file here).
const IMAGES = { goblinomics: 'media/goblinomics.png', goblinring: 'media/goblin-ring.png', goblinsanta: 'media/goblinomics-santa.png' };
const images = {};
function styleImage(style) {
  if (!IMAGES[style]) return null;
  if (!images[style]) {
    const img = new Image();
    img.onload = () => { force = true; }; // redraw once it is in
    img.src = IMAGES[style];
    images[style] = img;
  }
  return images[style].complete && images[style].naturalWidth ? images[style] : null;
}
function drawStyled(p) {
  const { x, y, w, h } = p, col = '#' + p.c;
  if (IMAGES[p.s]) { // the image keeps its own colours
    const img = styleImage(p.s);
    if (img) ctx.drawImage(img, x, y, w, h);
    return;
  }
  ctx.fillStyle = col; ctx.strokeStyle = col;
  switch (p.s) {
    case 'star': ctx.fillStyle = '#ffd24a'; drawStar(x, y, w, h); break;
    case 'arrow': case 'arrowdown': { ctx.beginPath(); const up = !!p.flip && p.s === 'arrow'; if (up) { ctx.moveTo(x, y + h); ctx.lineTo(x + w, y + h); ctx.lineTo(x + w / 2, y); } else { ctx.moveTo(x, y); ctx.lineTo(x + w, y); ctx.lineTo(x + w / 2, y + h); } ctx.closePath(); ctx.fill(); break; }
    case 'plus': case 'minus': {
      const m = Math.min(w, h), cx = x + w / 2, cy = y + h / 2, r = m * 0.42;
      ctx.fillStyle = '#7a1410'; ctx.strokeStyle = '#d8b04a'; ctx.lineWidth = 1.2;
      ctx.beginPath(); ctx.rect(cx - r, cy - r, r * 2, r * 2); ctx.fill(); ctx.stroke();
      ctx.strokeStyle = '#ffe9a8'; ctx.lineWidth = 2; ctx.beginPath();
      ctx.moveTo(cx - r * 0.55, cy); ctx.lineTo(cx + r * 0.55, cy);
      if (p.s === 'plus') { ctx.moveTo(cx, cy - r * 0.55); ctx.lineTo(cx, cy + r * 0.55); }
      ctx.stroke(); break;
    }
    case 'check': ctx.strokeStyle = '#ffd24a'; ctx.lineWidth = 2.4; ctx.beginPath(); ctx.moveTo(x + w * 0.15, y + h * 0.55); ctx.lineTo(x + w * 0.4, y + h * 0.82); ctx.lineTo(x + w * 0.88, y + h * 0.2); ctx.stroke(); break;
    case 'ring': ctx.strokeStyle = '#c9a548'; ctx.lineWidth = 2; ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2 - 1, 0, 7); ctx.stroke(); break;
    case 'coin': ctx.fillStyle = '#d9a82c'; ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2, 0, 7); ctx.fill(); ctx.fillStyle = '#8a6514'; ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 4, 0, 7); ctx.fill(); break;
    case 'tracking': { // a minimap tracking icon (art/tex/minimap/tracking/...); else the coin stand-in
      const im = p.f && tinted(`art/tex/${texKey(p.f)}.png`, p.c);
      if (im) { ctx.drawImage(im, x, y, w, h); break; }
      ctx.fillStyle = '#d9a82c'; ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2, 0, 7); ctx.fill(); break;
    }
    case 'tex': { // a Blizzard texture drawn as is (art/tex/...); else the outline stand-in below
      const im = p.f && tinted(`art/tex/${texKey(p.f)}.png`, p.c);
      if (im) { ctx.drawImage(im, x, y, w, h); break; }
      ctx.globalAlpha *= 0.5; ctx.strokeRect(x + 0.5, y + 0.5, w - 1, h - 1); break;
    }
    case 'icon': drawItemIcon(p); break;
    case 'cog': { // Media/Cog.tga (white cog, alpha) tinted by the vertex colour (art/addon/cog.png); else a drawn stand-in
      const im = tinted('art/addon/cog.png', p.c);
      if (im) { ctx.drawImage(im, x, y, w, h); break; }
      const cx = x + w / 2, cy = y + h / 2, R = Math.min(w, h) / 2, teeth = 8;
      ctx.beginPath();
      for (let i = 0; i < teeth * 2; i++) {
        const a0 = (i / (teeth * 2)) * Math.PI * 2, a1 = ((i + 1) / (teeth * 2)) * Math.PI * 2, rad = i % 2 ? R * 0.74 : R;
        ctx.lineTo(cx + Math.cos(a0) * rad, cy + Math.sin(a0) * rad); ctx.lineTo(cx + Math.cos(a1) * rad, cy + Math.sin(a1) * rad);
      }
      ctx.closePath(); ctx.arc(cx, cy, R * 0.32, 0, Math.PI * 2, true); ctx.fill('evenodd'); break;
    }
    case 'paperplane': { // Media/PaperPlane.tga tinted by the vertex colour: the polygons of scripts/paper_plane.lua (y up)
      const pt = (u, v) => [x + u * w, y + (1 - v) * h];
      const tri = (a, b, c) => { ctx.beginPath(); ctx.moveTo(...pt(...a)); ctx.lineTo(...pt(...b)); ctx.lineTo(...pt(...c)); ctx.closePath(); ctx.fill(); };
      const TIP = [0.94, 0.86], WING = [0.06, 0.50], KEEL = [0.44, 0.40], TAIL = [0.60, 0.10];
      tri(TIP, WING, KEEL);
      tri(TIP, KEEL, TAIL);
      ctx.fillStyle = 'rgba(0,0,0,.38)'; tri(TIP, KEEL, TAIL); break;
    }
    case 'reset': { // Media/Reset.tga tinted by the vertex colour: the ring and head of scripts/reset_arrow.lua (y up)
      const pt = (u, v) => [x + u * w, y + (1 - v) * h];
      const R = 0.32, T = 0.13, g0 = 20 * Math.PI / 180, g1 = 80 * Math.PI / 180, steps = 40;
      ctx.beginPath();
      for (let i = 0; i <= steps; i++) { const a = g1 + (2 * Math.PI - (g1 - g0)) * i / steps; ctx.lineTo(...pt(0.5 + Math.cos(a) * (R + T / 2), 0.5 + Math.sin(a) * (R + T / 2))); }
      for (let i = steps; i >= 0; i--) { const a = g1 + (2 * Math.PI - (g1 - g0)) * i / steps; ctx.lineTo(...pt(0.5 + Math.cos(a) * (R - T / 2), 0.5 + Math.sin(a) * (R - T / 2))); }
      ctx.closePath(); ctx.fill();
      const ux = Math.cos(g0), uy = Math.sin(g0), tx = -uy, ty = ux, bx = 0.5 + ux * R, by = 0.5 + uy * R;
      ctx.beginPath(); ctx.moveTo(...pt(bx + ux * 0.17, by + uy * 0.17)); ctx.lineTo(...pt(bx - ux * 0.17, by - uy * 0.17));
      ctx.lineTo(...pt(bx + tx * 0.22, by + ty * 0.22)); ctx.closePath(); ctx.fill(); break;
    }
    case 'slate': drawSlate(p); break;
    case 'circle': ctx.fillStyle = 'rgba(30,40,30,.9)'; ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2, 0, 7); ctx.fill(); ctx.strokeStyle = '#6b5a2a'; ctx.lineWidth = 3; ctx.stroke(); break;
    case 'ringframe': ctx.strokeStyle = '#6b5a2a'; ctx.lineWidth = 3; ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2 - 1.5, 0, 7); ctx.stroke(); break; // portrait ring: hollow
    case 'disc': ctx.beginPath(); ctx.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2, 0, 7); ctx.fill(); break; // white disc, tinted
    case 'magnifier': ctx.lineWidth = 1.5; ctx.strokeStyle = '#9a9a9a'; ctx.beginPath(); ctx.arc(x + w * 0.4, y + h * 0.4, w * 0.3, 0, 7); ctx.moveTo(x + w * 0.62, y + h * 0.62); ctx.lineTo(x + w * 0.95, y + h * 0.95); ctx.stroke(); break;
    case 'chat': ctx.lineWidth = 1.5; ctx.strokeStyle = '#d8d8d8'; ctx.fillStyle = 'rgba(216,216,216,.25)'; ctx.beginPath(); ctx.moveTo(x + w * 0.12, y + h * 0.15); ctx.lineTo(x + w * 0.88, y + h * 0.15); ctx.lineTo(x + w * 0.88, y + h * 0.62); ctx.lineTo(x + w * 0.5, y + h * 0.62); ctx.lineTo(x + w * 0.28, y + h * 0.85); ctx.lineTo(x + w * 0.28, y + h * 0.62); ctx.lineTo(x + w * 0.12, y + h * 0.62); ctx.closePath(); ctx.fill(); ctx.stroke(); break; // speech bubble
    case 'glow': { const g = ctx.createRadialGradient(x + w / 2, y + h / 2, 0, x + w / 2, y + h / 2, w / 2); g.addColorStop(0, 'rgba(255,255,255,.5)'); g.addColorStop(1, 'rgba(255,255,255,0)'); ctx.fillStyle = g; ctx.fillRect(x, y, w, h); break; }
    default: ctx.globalAlpha *= 0.5; ctx.strokeStyle = col; ctx.lineWidth = 1; ctx.strokeRect(x + 0.5, y + 0.5, w - 1, h - 1);
  }
}
function drawIcon(p) {
  const s = (p.s || '').toLowerCase();
  const cx = p.x + p.w / 2, cy = p.y + p.h / 2, r = Math.min(p.w, p.h) * 0.42;
  const color = s.includes('gold') ? ['#f2c230', '#a97c10'] : s.includes('silver') ? ['#cfd0d8', '#7d7f8c'] : s.includes('copper') ? ['#d0834a', '#7a4318'] : null;
  if (!color) { // an inline texture: an item icon, else the real texture (art/tex/...) cropped by its coordinates
    if (/interface\\icons\\/i.test(p.s)) return drawItemIcon({ x: p.x, y: p.y, w: p.w, h: p.h, id: p.s, tc: p.tc });
    const img = getArt(`art/tex/${texKey(p.s)}.png`);
    if (img) {
      const [l, r, t, b] = p.tc || [0, 1, 0, 1];
      ctx.drawImage(img, l * img.width, t * img.height, (r - l) * img.width, (b - t) * img.height, p.x, p.y, p.w, p.h);
      return;
    }
    ctx.strokeStyle = '#888'; ctx.strokeRect(p.x + 0.5, p.y + 0.5, p.w - 1, p.h - 1); return;
  }
  ctx.fillStyle = color[0]; ctx.strokeStyle = color[1]; ctx.lineWidth = 1;
  ctx.beginPath(); ctx.arc(cx, cy, r, 0, 7); ctx.fill(); ctx.stroke();
}
function paintBackdrop() {
  const g = ctx.createLinearGradient(0, 0, 0, H);
  g.addColorStop(0, '#16222c'); g.addColorStop(1, '#0a0f14');
  ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = 'rgba(255,255,255,.025)';
  for (let i = 0; i < 40; i++) ctx.fillRect((i * 337) % W, (i * 191) % H, 2, 2);
}
function render(list) {
  ctx.setTransform(SCALE, 0, 0, SCALE, 0, 0);
  ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'source-over';
  paintBackdrop();
  ctx.textBaseline = 'middle';
  for (const p of list) {
    ctx.save();
    if (p.clip) { ctx.beginPath(); ctx.rect(p.clip[0], p.clip[1], p.clip[2], p.clip[3]); ctx.clip(); }
    ctx.globalAlpha = p.a ?? 1;
    if (p.add) ctx.globalCompositeOperation = 'lighter';
    switch (p.k) {
      case 'r': {
        ctx.fillStyle = '#' + p.c;
        if (p.rot) { ctx.translate(p.x + p.w / 2, p.y + p.h / 2); ctx.rotate(p.rot); ctx.fillRect(-p.w / 2, -p.h / 2, p.w, p.h); }
        else { const x0 = Math.round(p.x), y0 = Math.round(p.y); ctx.fillRect(x0, y0, Math.max(1, Math.round(p.x + p.w) - x0), Math.max(1, Math.round(p.y + p.h) - y0)); }
        break;
      }
      case 'x':
        if (p.rot) { ctx.translate(p.x + p.w / 2, p.y + p.h / 2); ctx.rotate(p.rot); ctx.translate(-p.x - p.w / 2, -p.y - p.h / 2); }
        drawStyled(p); break;
      case 'i': drawIcon(p); break;
      case 'g': {
        const g = p.v ? ctx.createLinearGradient(0, p.y + p.h, 0, p.y) : ctx.createLinearGradient(p.x, 0, p.x + p.w, 0);
        const rgba = (c, a) => `rgba(${parseInt(c.slice(0, 2), 16)},${parseInt(c.slice(2, 4), 16)},${parseInt(c.slice(4, 6), 16)},${a})`;
        g.addColorStop(0, rgba(p.c, p.a)); g.addColorStop(1, rgba(p.c2, p.a2));
        ctx.globalAlpha = 1; ctx.fillStyle = g; ctx.fillRect(p.x, p.y, p.w, p.h); break;
      }
      case 't':
        ctx.font = `${p.sz}px ${FONT}`;
        ctx.fillStyle = 'rgba(0,0,0,.85)'; ctx.fillText(p.s, p.x + 1, p.y + 1);
        ctx.fillStyle = '#' + p.c; ctx.fillText(p.s, p.x, p.y);
        break;
      case 'l':
        ctx.strokeStyle = '#' + p.c; ctx.lineWidth = p.th; ctx.lineCap = 'round';
        ctx.beginPath(); ctx.moveTo(p.x1, p.y1); ctx.lineTo(p.x2, p.y2); ctx.stroke(); break;
    }
    ctx.restore();
  }
}

// ---------- loop ----------
let last = performance.now();
function loop(now) {
  const dt = Math.min(0.1, (now - last) / 1000);
  last = now;
  if (state.fns) {
    try {
      const json = state.fns.frame(dt, force);
      force = false;
      if (json) render(JSON.parse(json));
    } catch (e) { addError('Frame error: ' + (e && e.message || e), e && e.stack); state.fns = null; }
  }
  requestAnimationFrame(loop);
}

// ---------- input ----------
function pos(ev) {
  const r = canvas.getBoundingClientRect();
  return [(ev.clientX - r.left) * W / r.width, (ev.clientY - r.top) * H / r.height];
}
const guard = (fn) => (...a) => { if (!state.fns) return; try { fn(...a); } catch (e) { addError('Input error: ' + (e && e.message || e), e && e.stack); } };
canvas.addEventListener('mousemove', guard((e) => { const [x, y] = pos(e); state.fns.move(x, y); canvas.style.cursor = state.fns.cursor() === 'default' ? 'default' : state.fns.cursor(); }));
// Modifiers travel with the click (shift-click, ctrl-click; Cmd counts as Ctrl on a Mac).
const mods = (e) => [e.shiftKey, e.ctrlKey || e.metaKey, e.altKey];
canvas.addEventListener('mousedown', guard((e) => { canvas.focus(); const [x, y] = pos(e); state.fns.down(x, y, e.button === 2 ? 2 : 1, ...mods(e)); e.preventDefault(); }));
window.addEventListener('mouseup', guard((e) => { const [x, y] = pos(e); state.fns.up(x, y, e.button === 2 ? 2 : 1, ...mods(e)); }));
canvas.addEventListener('contextmenu', (e) => e.preventDefault());
canvas.addEventListener('wheel', guard((e) => { const [x, y] = pos(e); state.fns.wheel(x, y, e.deltaY < 0 ? 1 : -1); e.preventDefault(); }), { passive: false });
canvas.addEventListener('keydown', guard((e) => {
  if (e.ctrlKey || e.metaKey || e.altKey) return;
  if (e.key === 'Backspace' || e.key === 'Enter' || e.key === 'Escape') { state.fns.key(e.key); e.preventDefault(); }
  else if (e.key.length === 1) { state.fns.char(e.key); e.preventDefault(); }
}));

// ---------- controls ----------
$('reload').onclick = () => start();
$('randomize').onclick = () => { state.seed = Math.floor(Math.random() * 1e6) + 1; localStorage.setItem('pg.seed', state.seed); start(); };
$('scan').onclick = guard(() => state.fns.scan());
document.querySelectorAll('input[name=mode]').forEach((r) => r.addEventListener('change', guard(() => { state.mode = r.value; if (r.checked) state.fns.mode(r.value); })));
// Run the real Auctionator: kept in the URL (?addons=Auctionator) so a reload keeps it.
const withAuctionator = $('withAuctionator');
withAuctionator.checked = state.addons.split(',').includes('Auctionator');
withAuctionator.onchange = () => {
  const rest = state.addons.split(',').filter((n) => n && n !== 'Auctionator');
  state.addons = (withAuctionator.checked ? ['Auctionator', ...rest] : rest).join(',');
  if (state.addons) params.set('addons', state.addons); else params.delete('addons');
  window.history.replaceState(null, '', '?' + params.toString());
  start();
};
const slash = $('slash');
const history = []; let hi = 0;
function runSlash() { const t = slash.value.trim(); if (!t) return; history.push(t); hi = history.length; slash.value = ''; if (state.fns) guard(() => state.fns.slash(t))(); }
$('run').onclick = runSlash;
slash.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') runSlash();
  else if (e.key === 'ArrowUp' && hi > 0) slash.value = history[--hi];
  else if (e.key === 'ArrowDown' && hi < history.length) slash.value = history[++hi] || '';
});

// handy for scripted checks (Playwright): window.pg
window.pg = { state, start, setMode: (m) => { state.mode = m; state.fns.mode(m); }, click: (x, y, b = 1) => { state.fns.down(x, y, b); state.fns.up(x, y, b); }, move: (x, y) => state.fns.move(x, y), slash: (t) => state.fns.slash(t), char: (c) => state.fns.char(c), key: (k) => state.fns.key(k), wheel: (x, y, d) => state.fns.wheel(x, y, d) };

requestAnimationFrame(loop);
start();
