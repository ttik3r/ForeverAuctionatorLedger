// Round 2: D's one line that opens into B's card. Every count shows once: closed, the line carries
// the counts; open, they move into the rows. Drag it anywhere; the spot is one saved setting
// (here localStorage, in game AHLEDGER_DB), so all three skins and later visits use it.
// Needs mail.js first (SCENARIOS, esc, plural, subject, names, IDLE_MS, SHOW_MS, TAKE_MS).
const POS_KEY = 'ahl-mail-toast-pos', W = 420, TOP = 16;
let numStyle = 'coins';
const mounts = [];

const group = n => n.toLocaleString('en-US');
// Money as the addon draws it. coins: the client's coin icons (GetCoinTextureString); short: 249.4k above
// 10,000 gold; letters: round 1.
function money(c, sign) {
  const neg = c < 0; c = Math.abs(Math.round(c));
  const g = Math.floor(c / 10000), s = Math.floor(c / 100) % 100, cp = c % 100;
  const pre = sign ? (neg ? '-' : '+') : '';
  let body;
  if (numStyle === 'letters') {
    const p = [];
    if (g) p.push(`${group(g)}<span class="g">g</span>`);
    if (s && g < 1000) p.push(`${s}<span class="s">s</span>`);
    body = p.join(' ') || '0';
  } else if (numStyle === 'short' && g >= 10000) {
    body = `${(g / 1000).toFixed(g >= 100000 ? 0 : 1)}k<span class="coin g"></span>`;
  } else {
    const p = [];
    if (g) p.push(`${group(g)}<span class="coin g"></span>`);
    if (s && g < 1000) p.push(`${s}<span class="coin s"></span>`);
    if (!g && cp) p.push(`${cp}<span class="coin c"></span>`);
    body = p.join(' ') || '0';
  }
  return `<span class="num ${sign ? (neg ? 'neg' : 'pos') : ''}">${pre}${body}</span>`;
}

const KINDS = [
  { k: 'sold', word: () => 'sold', cash: 1 },
  { k: 'gold', word: n => plural(n, 'gold mail', 'gold mails'), cash: 1 },
  { k: 'cod', word: () => 'COD paid', cash: -1, short: () => 'COD' },
  { k: 'won', word: () => 'won', v: 'in bags' },
  { k: 'expired', word: () => 'expired', v: 'to relist' },
  { k: 'cancelled', word: () => 'cancelled', v: 'to relist' },
];
function summarize(taken) {
  const kinds = KINDS.map(K => ({ ...K, list: taken.filter(m => m.k === K.k) })).filter(K => K.list.length);
  const cashKinds = kinds.filter(K => K.cash);
  const net = cashKinds.reduce((a, K) => a + K.cash * K.list.reduce((b, m) => b + m.money, 0), 0);
  const n = K => `<span class="num">${K.list.length}</span>`;
  return {
    any: kinds.length > 0, mails: taken.length, multi: kinds.length > 1,
    total: cashKinds.length ? money(net, true) : '',
    // closed line: expired + cancelled as one "back" count (the open rows split them)
    counts: (() => {
      const back = kinds.filter(K => K.v === 'to relist').reduce((a, K) => a + K.list.length, 0);
      const parts = kinds.filter(K => K.v !== 'to relist').map(K => `${n(K)} ${(K.short || K.word)(K.list.length)}`);
      if (back) parts.push(`<span class="num">${back}</span> back`);
      return parts.join(' · ');
    })(),
    rows: kinds.map(K => ({
      l: `${n(K)} ${K.word(K.list.length)}`,
      d: K.k === 'gold' ? esc(K.list.map(m => m.from).join(', ')) : names(K.list),
      // one money row is the total already: no second copy of it
      v: K.cash ? (cashKinds.length > 1 ? money(K.cash * K.list.reduce((b, m) => b + m.money, 0), true) : '') : K.v,
    })),
  };
}

function lineCardHtml(sm) {
  return `<div class="hd"><span class="ti">Mail</span>${sm.total ? `<span class="total">${sm.total}</span>` : ''}
      <span class="counts">${sm.counts}</span>${sm.multi ? `<span class="mails"><span class="num">${sm.mails}</span> ${plural(sm.mails, 'mail', 'mails')}</span>` : ''}
      <span class="chev">&#9654;</span><button class="x" aria-label="Dismiss">x</button></div>
    <div class="exp"><div><div class="rows">${sm.rows.map(r => `<span class="l">${r.l}</span><span class="d">${r.d}</span><span class="v">${r.v}</span>`).join('')}</div>
      <div class="ft"><span>Drag to move · right-click to close</span><button class="act">Open Activity</button></div></div></div>
    <div class="bar"></div>`;
}

function loadPos() { try { return JSON.parse(localStorage.getItem(POS_KEY)) || { dx: 0, dy: 0 }; } catch { return { dx: 0, dy: 0 }; } }
function savePos(p) { localStorage.setItem(POS_KEY, JSON.stringify(p)); mounts.forEach(m => m.place(p)); }

function mountLineCard(card, skin, scenarioKey) {
  const scene = card.querySelector('.scene');
  scene.dataset.skin = skin;
  scene.innerHTML = `<div class="mailbox"><div class="mt">Inbox<button class="x" aria-label="Close mailbox">x</button></div><div class="list"></div>
      <div class="mb"><button class="btn open">Open All</button><span class="left"></span></div></div>
    <button class="btn reopen">Reopen mailbox</button><div class="home"></div>
    <div class="mt2" role="status" aria-live="polite"></div><div class="note"></div>`;
  const box = scene.querySelector('.mailbox'), list = scene.querySelector('.list'), left = scene.querySelector('.left');
  const toast = scene.querySelector('.mt2'), note = scene.querySelector('.note'), openBtn = scene.querySelector('.open');
  let mails = SCENARIOS[scenarioKey].mails.slice(), taken = [], idle = null, burst = null, hideT = null, barAnim = null, pending = false, hovered = false;
  let pos = loadPos(), drag = null;

  function drawList() {
    list.innerHTML = mails.slice(0, 9).map((m, i) => `<div class="mail" data-i="${i}"><span class="ic ${m.k}"></span><span class="tx"><div class="from">${esc(m.from)}</div><div class="subj">${esc(subject(m))}</div></span></div>`).join('')
      + (mails.length > 9 ? `<div class="more">+${mails.length - 9} more</div>` : '');
    left.textContent = `${mails.length} ${plural(mails.length, 'mail', 'mails')}`;
    openBtn.disabled = !mails.length || !!burst;
  }
  function flash(t) { note.textContent = t; note.classList.add('show'); setTimeout(() => note.classList.remove('show'), 2600); }

  // keep it on screen, like SetClampedToScreen
  function clamp(p) {
    const sw = scene.clientWidth, sh = scene.clientHeight, h = toast.offsetHeight || 30;
    const x0 = sw / 2 - W / 2, minDx = -x0, maxDx = sw - W - x0;
    return { dx: Math.round(Math.min(maxDx, Math.max(minDx, p.dx))), dy: Math.round(Math.min(sh - h - TOP, Math.max(-TOP, p.dy))) };
  }
  function place(p) { pos = p; toast.style.setProperty('--dx', p.dx + 'px'); toast.style.setProperty('--dy', p.dy + 'px'); }

  const visible = () => toast.classList.contains('show');
  function hide() { clearTimeout(hideT); barAnim?.cancel(); toast.classList.replace('show', 'hide'); }
  function arm(rest = SHOW_MS) {
    clearTimeout(hideT); barAnim?.cancel();
    barAnim = toast.querySelector('.bar').animate([{ transform: 'scaleX(1)' }, { transform: 'scaleX(0)' }], { duration: SHOW_MS, easing: 'linear', fill: 'forwards' });
    barAnim.currentTime = SHOW_MS - rest;
    hideT = setTimeout(hide, rest);
  }
  function pause() { clearTimeout(hideT); barAnim?.pause(); }
  function resume() {
    if (!visible() || toast.classList.contains('open') || hovered || drag) return;
    const rest = Math.max(600, SHOW_MS - (barAnim?.currentTime || 0));
    barAnim?.play(); clearTimeout(hideT); hideT = setTimeout(hide, rest);
  }
  function show() {
    pending = false;
    const sm = summarize(taken);
    if (!sm.any) { flash('No toast: nothing sold, won, returned or paid'); return; }
    toast.innerHTML = lineCardHtml(sm);
    toast.classList.remove('hide', 'open');
    place(clamp(pos));
    void toast.offsetWidth;
    toast.classList.add('show');
    arm();
  }
  function toggle() {
    const open = toast.classList.toggle('open');
    if (open) pause(); else arm();
    // opening grows downward: pull it back up if that runs off the bottom, after the height settles
    setTimeout(() => { const c = clamp(pos); if (c.dy !== pos.dy) place(c); }, 220);
  }

  function take(i) {
    const m = mails[i]; if (!m) return;
    const row = list.querySelector(`.mail[data-i="${i}"]`);
    mails.splice(i, 1); taken.push(m);
    if (row) { row.classList.add('taken'); setTimeout(drawList, 140); } else drawList();
    pending = true; clearTimeout(idle); idle = setTimeout(show, IDLE_MS);
  }
  function openAll() {
    if (burst || !mails.length) return;
    if (!toast.classList.contains('open')) hide();
    openBtn.disabled = true;
    burst = setInterval(() => { if (!mails.length) { clearInterval(burst); burst = null; drawList(); return; } take(0); }, TAKE_MS);
  }

  list.onclick = e => { const r = e.target.closest('.mail'); if (r && !burst) take(+r.dataset.i); };
  openBtn.onclick = openAll;
  scene.querySelector('.mt .x').onclick = () => { clearInterval(burst); burst = null; box.classList.add('closed'); if (pending) { clearTimeout(idle); show(); } };
  scene.querySelector('.reopen').onclick = () => { box.classList.remove('closed'); mails = SCENARIOS[scenarioKey].mails.slice(); taken = []; drawList(); };

  toast.onmouseenter = () => { hovered = true; pause(); };
  toast.onmouseleave = () => { hovered = false; resume(); };
  toast.oncontextmenu = e => { e.preventDefault(); hide(); };
  toast.onclick = e => {
    if (e.target.closest('.x')) hide();
    else if (e.target.closest('.act')) { hide(); flash('Opens Ledger > Activity, filtered to mail'); }
  };
  toast.onpointerdown = e => {
    if (e.button !== 0 || e.target.closest('button') || !visible()) return;
    drag = { x: e.clientX, y: e.clientY, p: pos, moved: false };
    toast.setPointerCapture(e.pointerId);
    pause();
  };
  toast.onpointermove = e => {
    if (!drag) return;
    const ddx = e.clientX - drag.x, ddy = e.clientY - drag.y;
    if (!drag.moved && Math.hypot(ddx, ddy) < 4) return;
    if (!drag.moved) { drag.moved = true; toast.classList.add('drag'); scene.classList.add('dragging'); }
    place(clamp({ dx: drag.p.dx + ddx, dy: drag.p.dy + ddy }));
  };
  const end = () => {
    if (!drag) return;
    const moved = drag.moved; drag = null;
    toast.classList.remove('drag'); scene.classList.remove('dragging');
    if (moved) { savePos(pos); resume(); } else toggle();
  };
  toast.onpointerup = end;
  toast.onpointercancel = end;

  place(pos);
  drawList();
  return { openAll, place: p => place(clamp(p)) };
}
