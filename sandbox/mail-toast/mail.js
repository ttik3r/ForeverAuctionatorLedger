// Mail summary toast mockups. Each card has its own mailbox: take mails one by one (click a row) or
// Open all (a mass opener, one mail every 160 ms). B and D show 1.5 s after the last take, or at once
// when the mailbox closes with takes still pending. C is docked to the mailbox and counts live.
const AH = 'Orgrimmar Auction House';
const IDLE_MS = 1500, SHOW_MS = 8000, TAKE_MS = 160;

// money in copper
const sold = (item, qty, net) => ({ k: 'sold', from: AH, item, qty, money: net });
const won = (item, qty) => ({ k: 'won', from: AH, item, qty });
const expired = (item, qty) => ({ k: 'expired', from: AH, item, qty });
const cancelled = (item, qty) => ({ k: 'cancelled', from: AH, item, qty });
const gold = (from, subj, money) => ({ k: 'gold', from, subj, money });
const cod = (from, item, qty, money) => ({ k: 'cod', from, item, qty, money });
const letter = (from, subj) => ({ k: 'letter', from, subj });
const G = g => Math.round(g * 10000);

const LONG = ['Formula: Enchant Weapon - Crusader', 'Pattern: Robe of the Archmage', 'Schematic: Gnomish Battle Chicken', 'Recipe: Elixir of the Mongoose', 'Plans: Lionheart Helm'];
const SCENARIOS = {
  typical: { label: 'Typical sales run (14 mails)', mails: [
    sold('Peacebloom', 20, G(412.3)), sold('Arcanite Bar', 1, G(1620)), won('Black Lotus', 1), sold('Earthroot', 20, G(288)),
    expired('Felcloth', 10), sold('Flask of the Titans', 1, G(1210)), gold('Kazrok', 'Rent', G(340)), sold('Major Healing Potion', 5, G(95.5)),
    cancelled('Righteous Orb', 1), sold('Runecloth', 20, G(64)), won('Silk Cloth', 200), expired('Elemental Fire', 5),
    cod('Vendorbro', 'Thorium Ore', 20, G(120)), sold('Thorium Bar', 20, G(290)) ] },
  back: { label: 'Only returns (8 expired / cancelled)', mails: [
    expired('Felcloth', 10), expired('Elemental Fire', 5), expired('Righteous Orb', 1), cancelled('Arcanite Bar', 1),
    expired('Mooncloth', 2), expired('Black Lotus', 1), cancelled('Major Mana Potion', 5), expired('Runecloth', 20) ] },
  gold: { label: 'One gold mail from an alt', mails: [ gold('Grubnik', 'Bank run', G(5000)) ] },
  big: { label: 'Worst case: 50 mails, long names, 6-digit gold', mails: Array.from({ length: 50 }, (_, i) =>
    i % 9 === 4 ? won(LONG[i % 5] + ' (Rank ' + (i % 3 + 1) + ')', 1)
    : i % 7 === 3 ? expired(LONG[(i + 2) % 5], 1)
    : i === 20 ? cod('Mightylongcharactername', 'Large Brilliant Shard', 200, G(8640.5))
    : sold(LONG[i % 5] + (i % 2 ? ' (Rank 2)' : ''), i % 4 + 1, G(1234.56 * (i % 11 + 1)))) },
  letters: { label: 'Nothing of value (2 letters)', mails: [ letter('Kazrok', 'Raid tonight?'), letter('Customer Support', 'Your ticket') ] },
};

function coins(c, sign) {
  const neg = c < 0; c = Math.abs(Math.round(c));
  const g = Math.floor(c / 10000), s = Math.floor(c / 100) % 100, cp = c % 100;
  const p = [];
  if (g) p.push(`${g.toLocaleString('en-US')}<span class="g">g</span>`);
  if (s && g < 1000) p.push(`${s}<span class="s">s</span>`);
  if (!g && cp) p.push(`${cp}<span class="c">c</span>`);
  return (sign ? (neg ? '-' : '+') : '') + (p.join(' ') || '0');
}
const esc = s => String(s).replace(/[&<>"]/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[ch]));
const plural = (n, a, b) => n === 1 ? a : b;
const subject = m => ({
  sold: `Auction successful: ${m.item}${m.qty > 1 ? ` (${m.qty})` : ''}`,
  won: `Auction won: ${m.item}${m.qty > 1 ? ` (${m.qty})` : ''}`,
  expired: `Auction expired: ${m.item}${m.qty > 1 ? ` (${m.qty})` : ''}`,
  cancelled: `Auction canceled: ${m.item}${m.qty > 1 ? ` (${m.qty})` : ''}`,
  gold: m.subj, cod: `COD: ${m.item} (${m.qty})`, letter: m.subj,
}[m.k]);
const names = list => {
  const n = list.map(m => m.qty > 1 ? `${m.item} x${m.qty}` : m.item);
  return esc(n.slice(0, 2).join(', ')) + (n.length > 2 ? ` +${n.length - 2} more` : '');
};

// What the toast shows, from the mails taken this visit. Letters count as mails but add no row.
function summary(taken) {
  const by = k => taken.filter(m => k.includes(m.k));
  const sum = l => l.reduce((a, m) => a + m.money, 0);
  const s = by(['sold']), w = by(['won']), b = by(['expired', 'cancelled']), g = by(['gold']), c = by(['cod']);
  const e = b.filter(m => m.k === 'expired').length;
  const rows = [];
  if (s.length) rows.push({ key: 'sold', l: `Sold ${s.length}`, d: names(s), v: coins(sum(s), true), cls: 'pos' });
  if (g.length) rows.push({ key: 'gold', l: `Gold mail ${g.length}`, d: esc(g.map(m => m.from).join(', ')), v: coins(sum(g), true), cls: 'pos' });
  if (c.length) rows.push({ key: 'cod', l: `COD paid ${c.length}`, d: names(c), v: coins(-sum(c), true), cls: 'neg' });
  if (w.length) rows.push({ key: 'won', l: `Won ${w.length}`, d: names(w), v: 'in bags', cls: 'mute' });
  if (b.length) rows.push({ key: 'back', l: `Back ${b.length}`, d: [e && `${e} expired`, b.length - e && `${b.length - e} cancelled`].filter(Boolean).join(', '), v: 'to relist', cls: 'mute' });
  const net = sum(s) + sum(g) - sum(c);
  const items = w.length + b.length;
  return {
    mails: taken.length, rows, net,
    big: net ? `<span class="${net > 0 ? 'pos' : 'neg'}">${coins(net, true)}</span>` : `${items} ${plural(items, 'item', 'items')} back in bags`,
    line: [net && coins(net, true), s.length && `${s.length} sold`, w.length && `${w.length} won`, b.length && `${b.length} back`, c.length && `${c.length} COD`].filter(Boolean).join(' · '),
  };
}
const rowsHtml = sm => `<div class="rows">${sm.rows.map(r => `<span class="l">${r.l}</span><span class="d">${r.d}</span><span class="v ${r.cls}" data-k="${r.key}">${r.v}</span>`).join('')}</div>`;

function toastHtml(v, sm) {
  if (v === 'b') return `<div class="hd"><span class="ti">Mail collected</span><span class="n">${sm.mails} ${plural(sm.mails, 'mail', 'mails')}</span><button class="x" aria-label="Dismiss">x</button></div>
    <div class="big">${sm.big}</div>${rowsHtml(sm)}<div class="ft">Click: open Activity (mail)</div><div class="bar"></div>`;
  if (v === 'c') return `<div class="hd"><span class="ti">This visit</span><span class="n">${sm.mails} ${plural(sm.mails, 'mail', 'mails')}</span></div>
    <div class="big">${sm.mails ? sm.big : '<span class="mute">nothing yet</span>'}</div>${rowsHtml(sm)}<div class="ft">Goes when the mailbox closes</div>`;
  return `<div class="line"><span class="ti">Mail</span><span class="sum">${sm.line}</span><span class="chev">&#9654;</span></div>
    <div class="exp"><div>${rowsHtml(sm)}</div></div><div class="bar"></div>`;
}

function chatHtml(sm) {
  // A: today the addon says nothing; the client's own lines are all you get
  return sm.mails ? `<div>[Ledger records ${sm.mails} mails silently. Totals: Activity tab.]</div>` : '';
}

function mount(card, v, scenarioKey) {
  const scene = card.querySelector('.scene');
  scene.className = `scene v-${v}`;
  scene.innerHTML = `<div class="mailbox"><div class="mt">Inbox<button class="x" aria-label="Close mailbox">x</button></div><div class="list"></div>
      <div class="mb"><button class="btn open">Open All</button><span class="left"></span></div></div>
    <button class="btn reopen">Reopen mailbox</button>
    ${v === 'a' ? '<div class="chat"></div>' : '<div class="toast" role="status" aria-live="polite"></div>'}
    <div class="note"></div>`;
  const box = scene.querySelector('.mailbox'), list = scene.querySelector('.list'), left = scene.querySelector('.left');
  const toast = scene.querySelector('.toast'), note = scene.querySelector('.note'), chat = scene.querySelector('.chat');
  const openBtn = scene.querySelector('.open');
  let mails = SCENARIOS[scenarioKey].mails.slice(), taken = [], idle = null, burst = null, hideT = null, barAnim = null, pending = false;

  const VISIBLE = 9;
  function drawList() {
    list.innerHTML = mails.slice(0, VISIBLE).map((m, i) => `<div class="mail" data-i="${i}"><span class="ic ${m.k}"></span><span class="tx"><div class="from">${esc(m.from)}</div><div class="subj">${esc(subject(m))}</div></span></div>`).join('')
      + (mails.length > VISIBLE ? `<div class="more">+${mails.length - VISIBLE} more</div>` : '');
    left.textContent = `${mails.length} ${plural(mails.length, 'mail', 'mails')}`;
    openBtn.disabled = !mails.length || !!burst;
  }
  function flash(text) { note.textContent = text; note.classList.add('show'); setTimeout(() => note.classList.remove('show'), 2600); }

  function hide() {
    if (!toast) return;
    clearTimeout(hideT); barAnim?.cancel();
    toast.classList.replace('show', 'hide');
  }
  function arm() {
    clearTimeout(hideT);
    const bar = toast.querySelector('.bar');
    barAnim?.cancel();
    barAnim = bar?.animate([{ transform: 'scaleX(1)' }, { transform: 'scaleX(0)' }], { duration: SHOW_MS, easing: 'linear', fill: 'forwards' });
    hideT = setTimeout(hide, SHOW_MS);
  }
  function show() {
    pending = false;
    const sm = summary(taken);
    if (v === 'a') { chat.innerHTML = chatHtml(sm); return; }
    if (!sm.rows.length) { flash('No toast: nothing sold, won, returned or paid'); return; }
    toast.innerHTML = toastHtml(v, sm);
    toast.classList.remove('hide', 'open');
    void toast.offsetWidth;
    toast.classList.add('show');
    arm();
  }
  function liveC(prev) {
    const sm = summary(taken);
    toast.innerHTML = toastHtml('c', sm);
    toast.querySelectorAll('.v').forEach(el => {
      if (prev[el.dataset.k] !== el.innerHTML) { el.classList.add('bump'); requestAnimationFrame(() => requestAnimationFrame(() => el.classList.remove('bump'))); }
    });
  }
  function take(i) {
    const m = mails[i]; if (!m) return;
    const row = list.querySelector(`.mail[data-i="${i}"]`);
    const prev = {};
    if (v === 'c') toast.querySelectorAll('.v').forEach(el => prev[el.dataset.k] = el.innerHTML);
    mails.splice(i, 1); taken.push(m);
    const done = () => { drawList(); if (v === 'c') liveC(prev); };
    if (row) { row.classList.add('taken'); setTimeout(done, 140); } else done();
    if (v === 'c') return;
    pending = true;
    clearTimeout(idle);
    idle = setTimeout(show, IDLE_MS);
  }
  function openAll() {
    if (burst || !mails.length) return;
    if (v !== 'c') hide();
    openBtn.disabled = true;
    burst = setInterval(() => {
      if (!mails.length) { clearInterval(burst); burst = null; drawList(); return; }
      take(0);
    }, TAKE_MS);
  }
  function close() {
    clearInterval(burst); burst = null;
    box.classList.add('closed');
    if (v === 'c') { toast.classList.replace('show', 'hide'); return; }
    if (pending) { clearTimeout(idle); show(); }
  }
  function reopen() {
    box.classList.remove('closed');
    taken = [];
    if (v === 'c') { toast.classList.remove('hide'); toast.innerHTML = toastHtml('c', summary(taken)); toast.classList.add('show'); }
    drawList();
  }

  list.onclick = e => { const r = e.target.closest('.mail'); if (r && !burst) { if (v !== 'c' && toast?.classList.contains('show')) hide(); take(+r.dataset.i); } };
  openBtn.onclick = openAll;
  scene.querySelector('.mt .x').onclick = close;
  scene.querySelector('.reopen').onclick = reopen;
  if (toast) {
    toast.onmouseenter = () => { if (v !== 'c' && toast.classList.contains('show')) { clearTimeout(hideT); barAnim?.pause(); } };
    toast.onmouseleave = () => { if (v !== 'c' && toast.classList.contains('show')) { barAnim?.play(); hideT = setTimeout(hide, Math.max(400, SHOW_MS - (barAnim?.currentTime || 0))); } };
    toast.onclick = e => {
      if (e.target.closest('.x')) { hide(); return; }
      if (v === 'b') { hide(); flash('Opens Ledger > Activity, filtered to mail'); }
      if (v === 'd') toast.classList.toggle('open');
    };
    toast.oncontextmenu = e => { if (v !== 'c') { e.preventDefault(); hide(); } };
  }
  if (v === 'c') { toast.innerHTML = toastHtml('c', summary(taken)); toast.classList.add('show'); }
  drawList();
  return { openAll };
}
