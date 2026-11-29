/* Desk window mock: data + renderers. Skins live in skins.css (CSS variables only). */
const SKINS = [
  ['midnight', 'Midnight', 'The current look: navy-black panels, muted gold borders, green and red accents.'],
  ['obsidian', 'Obsidian', 'Neutral charcoal, amber labels, gold money, solid amber selected tab. Terminal-dense, no blue.'],
  ['ledger', 'Ledger', 'Parchment account book on a leather desk. Ink text, ruled lines, red margin rule, green and red ink.'],
  ['goblin', 'Goblin', 'Trading terminal: green-black, phosphor green and amber, faint grid, glowing chart line.'],
  ['stone', 'Stone', 'Native Blizzard feel: slate stone, bronze bevels, gold serif headings, button-style tabs.'],
];
const LAYOUTS = [
  ['classic', 'Classic', 'Today\'s arrangement: KPI row, chart plus movers, activity list.'],
  ['rail', 'Rail', 'Chart first: KPIs stacked in a left rail, big chart, movers as a ticker, short activity strip.'],
  ['compact', 'Compact', 'Dense: slim stats bar, tall chart and movers, two-column activity. Built for the small AH frame.'],
];

const D = {
  tabs: ['Desk', 'Market', 'Activity', 'Items', 'Deals'],
  ranges: ['7d', '30d', '90d', 'All'],
  kpis: [
    { l: 'Net (30d)', v: '+45.9', coin: 'g', cls: 'pos', sub: '+45.9g vs previous 30 days', subcls: 'pos' },
    { l: 'Sold', v: '57', coin: 'g', sub: '2024 units in 293 sales' },
    { l: 'Sale rate', v: '75%', sub: 'of postings sold, not expired' },
    { l: 'On the AH', v: '0', coin: 'c', sub: '0 postings, none expire within 2h' },
  ],
  days: ['11/23', '11/24', '11/25', '11/26', '11/27', '11/28', '11/29'],
  cum: [15, 22, 19, 26, 33, 39, 45.9],
  daily: [15, 7, -3, 7, 7, 6, 6.9],
  movers: [
    ['Copper Ore', 31.4, 'common', ['#b8683a', '#6e3a1c']],
    ['Linen Cloth', 12.8, 'common', ['#e8e4d8', '#9a968a']],
    ['Light Leather', 8.2, 'common', ['#c89860', '#7a5530']],
    ['Lesser Moonstone', 5.6, 'uncommon', ['#d8d8e8', '#7c7ca0']],
    ['Peacebloom', -3.7, 'common', ['#e8a0c0', '#4a8a3a']],
    ['Mageroyal', -9.4, 'common', ['#a070c0', '#3a6a3a']],
    ['Tin Ore', -12.6, 'common', ['#a8b0b8', '#586068']],
    ['Rough Stone', -18.2, 'common', ['#9a9288', '#58524a']],
  ],
  activity: [
    ['2m', 'sold', 'uncommon', 'Banded Cloak of the Owl', 1, 4136, ['#6a9a58', '#2a4a22']],
    ['11m', 'sold', 'common', 'Copper Ore', 22, 10820, ['#b8683a', '#6e3a1c']],
    ['26m', 'posted', 'common', 'Linen Cloth', 40, 24000, ['#e8e4d8', '#9a968a']],
    ['48m', 'bought', 'common', 'Light Leather', 20, -8520, ['#c89860', '#7a5530']],
    ['1h', 'expired', 'uncommon', 'Lesser Moonstone', 2, null, ['#d8d8e8', '#7c7ca0']],
    ['1h', 'sold', 'common', 'Peacebloom', 15, 1275, ['#e8a0c0', '#4a8a3a']],
    ['2h', 'cancelled', 'common', 'Tin Ore', 10, null, ['#a8b0b8', '#586068']],
    ['3h', 'sold', 'rare', 'Ornate Mithril Pants', 1, 148200, ['#5a7ac8', '#1e2e66']],
  ],
};
const BADGE = { sold: 'Sold', posted: 'Posted', bought: 'Bought', expired: 'Expired', cancelled: 'Cancelled' };

/* ---------- helpers ---------- */
const coin = k => `<i class="coin ${k}"></i>`;
function money(c, signed) {
  const neg = c < 0, a = Math.abs(c);
  const g = Math.floor(a / 10000), s = Math.floor(a / 100) % 100, cc = a % 100;
  let out = '';
  if (g) out += `${g}${coin('g')}`;
  if (s) out += `${out ? ' ' : ''}${s}${coin('s')}`;
  if (cc || !out) out += `${out ? ' ' : ''}${cc}${coin('c')}`;
  return `<span class="num money">${signed ? (neg ? '-' : '+') : ''}${out}</span>`;
}
const icon = (cols, q) => `<i class="ico q-${q}" style="background:linear-gradient(135deg,${cols[0]},${cols[1]})"></i>`;
function spark(pct, seed) {
  const n = 10, pts = [];
  for (let i = 0; i < n; i++) {
    const t = i / (n - 1);
    const v = 0.5 + (pct > 0 ? 1 : -1) * (t - 0.5) * Math.min(1, Math.abs(pct) / 20 + 0.45) + Math.sin(i * 2.3 + seed) * 0.09;
    pts.push(`${(1 + t * 52).toFixed(1)},${(14 - Math.max(0, Math.min(1, v)) * 12).toFixed(1)}`);
  }
  return `<svg class="spark ${pct >= 0 ? 'up' : 'dn'}" width="54" height="16" viewBox="0 0 54 16"><polyline points="${pts.join(' ')}" fill="none" stroke-width="1.5"/></svg>`;
}
const pct = p => `<span class="num ${p >= 0 ? 'pos' : 'neg'}">${p >= 0 ? '+' : ''}${p.toFixed(1)}%</span>`;

/* ---------- components ---------- */
function nav(compact) {
  return `<nav class="nav">
    ${D.tabs.map((t, i) => `<span class="tab${i === 0 ? ' sel' : ''}">${t}</span>`).join('')}
    <span class="sp"></span>
    ${D.ranges.map(r => `<span class="rng${r === '30d' ? ' sel' : ''}">${r}</span>`).join('')}
    <span class="btn">Filters</span>
    <span class="btn gear"><svg width="14" height="14" viewBox="-7 -7 14 14"><circle r="4.6" fill="none" stroke="currentColor" stroke-width="2.6" stroke-dasharray="2.1 2.1"/><circle r="3.2" fill="none" stroke="currentColor" stroke-width="1.6"/></svg></span>
  </nav>`;
}
const panel = (title, right, body, cls = '') =>
  `<section class="panel ${cls}"><header class="ph"><span>${title}</span>${right || ''}</header><div class="pb">${body}</div></section>`;

const kpi = k => `<div class="kpi">
  <div class="lbl">${k.l}</div>
  <div class="val num ${k.cls || ''}">${k.v}${k.coin ? coin(k.coin) : ''}</div>
  <div class="sub ${k.subcls || ''}">${k.sub}</div></div>`;
const kpiRow = () => D.kpis.map(kpi).join('');
const statsBar = () => `<div class="stats">${D.kpis.map(k => `<div class="st">
  <div class="lbl">${k.l}</div>
  <div class="line"><span class="val num ${k.cls || ''}">${k.v}${k.coin ? coin(k.coin) : ''}</span><span class="sub ${k.subcls || ''}">${k.sub}</span></div></div>`).join('')}</div>`;

const chartPanel = (days) => panel(`Profit curve - ${days} days`, '', '<div class="chart"></div>', 'chartp');

const moversList = () => `<div class="mvlist">${D.movers.map((m, i) => `<div class="mv">
  ${icon(m[3], m[2])}<span class="nm q-${m[2]}">${m[0]}</span>${spark(m[1], i)}${pct(m[1])}</div>`).join('')}</div>`;
const moversPanel = () => panel('Top movers <small>watchlist, 30d</small>', '', moversList(), 'moversp');
const ticker = () => `<div class="panel ticker"><span class="tk-l">Movers</span>${[0, 1, 2, 3, 5, 7].map(i => D.movers[i]).map(m => `<span class="tk">
  ${icon(m[3], m[2])}<span class="nm q-${m[2]}">${m[0]}</span>${pct(m[1])}</span>`).join('')}</div>`;

function actRow(a) {
  const [ago, t, q, name, qty, amt, cols] = a;
  const m = amt == null ? '<span class="num none">&mdash;</span>'
    : `<span class="amt ${t === 'sold' ? 'pos' : t === 'bought' ? 'neg' : 'neu'}">${money(amt, t !== 'posted')}</span>`;
  return `<div class="ar"><span class="ago num">${ago} ago</span><span class="badge b-${t}">${BADGE[t]}</span>${icon(cols, q)}<span class="nm q-${q}">${name}</span><span class="qty num">x${qty}</span>${m}</div>`;
}
const viewAll = '<span class="link">View all</span>';
const activityPanel = (rows, cls = '') => panel('Recent activity', viewAll, `<div class="alist">${D.activity.slice(0, rows).map(actRow).join('')}</div>`, 'actp ' + cls);

/* ---------- layouts ---------- */
const LAYOUT_HTML = {
  classic: () => `${nav()}
    <div class="kpis">${kpiRow()}</div>
    <div class="mid">${chartPanel(30)}${moversPanel()}</div>
    ${activityPanel(6)}`,
  rail: () => `${nav()}
    ${ticker()}
    <div class="railwrap">
      <div class="rail">${kpiRow()}</div>
      <div class="rmain">${chartPanel(30)}${activityPanel(4)}</div>
    </div>`,
  compact: () => `${nav()}
    ${statsBar()}
    <div class="mid">${chartPanel(30)}${moversPanel()}</div>
    ${activityPanel(8, 'two')}`,
};

function windowHTML(skin, layout, w, h, caption) {
  return `<figure class="winwrap"><figcaption>${caption}</figcaption>
  <div class="win" data-skin="${skin}" data-layout="${layout}" style="width:${w}px;height:${h}px">
    <div class="titlebar"><span class="ttl">Auctionator Ledger Forever - Desk</span><span class="xbtn">X</span></div>
    <div class="body">${LAYOUT_HTML[layout]()}</div>
  </div></figure>`;
}

/* ---------- chart (inline SVG, sized to its container) ---------- */
function drawChart(el) {
  const W = el.clientWidth, H = el.clientHeight;
  const pl = 40, pr = 16, pt = 14, xl = 16;
  const bh = Math.max(34, Math.round(H * 0.2));
  const y0 = pt, y1 = H - xl - bh - 12;
  const by0 = y1 + 12, by1 = H - xl;
  const n = D.cum.length, iw = W - pl - pr;
  const X = i => pl + 12 + (iw - 24) * i / (n - 1);
  const Y = v => y1 - (v / 60) * (y1 - y0);
  const f = x => x.toFixed(1);
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}">`;
  [0, 20, 40, 60].forEach(v => {
    s += `<line class="g-grid" x1="${pl}" x2="${W - pr}" y1="${f(Y(v)) }" y2="${f(Y(v))}"/>`;
    s += `<text class="g-ax" x="${pl - 14}" y="${f(Y(v) + 3.5)}" text-anchor="end">${v}</text><circle class="g-coin" cx="${pl - 8}" cy="${f(Y(v))}" r="3"/>`;
  });
  for (let i = 0; i < n; i++) s += `<line class="g-vgrid" x1="${f(X(i))}" x2="${f(X(i))}" y1="${y0}" y2="${by1}"/>`;
  const pts = D.cum.map((v, i) => `${f(X(i))},${f(Y(v))}`).join(' ');
  s += `<polygon class="g-area" points="${f(X(0))},${f(y1)} ${pts} ${f(X(n - 1))},${f(y1)}"/>`;
  s += `<polyline class="g-glow" points="${pts}" fill="none"/>`;
  s += `<polyline class="g-line" points="${pts}" fill="none"/>`;
  D.cum.forEach((v, i) => s += `<rect class="g-pt" x="${f(X(i) - 2.5)}" y="${f(Y(v) - 2.5)}" width="5" height="5"/>`);
  const last = D.cum[n - 1];
  s += `<text class="g-last" x="${f(X(n - 1) - 8)}" y="${f(Y(last) - 8)}" text-anchor="end">${last}</text>`;
  /* bars */
  const mx = Math.max(...D.daily), mn = Math.min(0, ...D.daily);
  const bs = (by1 - by0) / (mx - mn), base = by0 + mx * bs;
  const bw = Math.min(30, (iw / n) * 0.5);
  s += `<line class="g-grid" x1="${pl}" x2="${W - pr}" y1="${f(base)}" y2="${f(base)}"/>`;
  s += `<text class="g-ax dim" x="${pl - 6}" y="${f(base + 3.5)}" text-anchor="end">net</text>`;
  D.daily.forEach((v, i) => {
    const h = Math.max(1, Math.abs(v) * bs), y = v >= 0 ? base - h : base;
    s += `<rect class="g-bar ${v >= 0 ? 'up' : 'dn'}" x="${f(X(i) - bw / 2)}" y="${f(y)}" width="${f(bw)}" height="${f(h)}"/>`;
  });
  D.days.forEach((d, i) => s += `<text class="g-ax" x="${f(X(i))}" y="${H - 3}" text-anchor="middle">${d}</text>`);
  el.innerHTML = s + '</svg>';
}

/* ---------- page ---------- */
const qs = new URLSearchParams(location.search);
const skin = SKINS.some(s => s[0] === qs.get('skin')) ? qs.get('skin') : 'midnight';
const layout = LAYOUTS.some(l => l[0] === qs.get('layout')) ? qs.get('layout') : 'classic';
const url = (s, l) => `?skin=${s}&layout=${l}`;

function switcher(label, items, cur, mk) {
  return `<div class="sw"><b>${label}</b>${items.map(i => `<a href="${mk(i[0])}" class="${i[0] === cur ? 'on' : ''}">${i[1]}</a>`).join('')}</div>`;
}
const sk = SKINS.find(s => s[0] === skin), ly = LAYOUTS.find(l => l[0] === layout);
document.getElementById('switchers').innerHTML =
  switcher('Skin', SKINS, skin, s => url(s, layout)) + switcher('Layout', LAYOUTS, layout, l => url(skin, l)) +
  `<p class="feel"><b>${sk[1]}:</b> ${sk[2]}<br><b>${ly[1]}:</b> ${ly[2]}</p>`;

let wins = windowHTML(skin, layout, 960, 560, `${sk[1]} / ${ly[1]} &mdash; 960 x 560`);
if (layout === 'compact') wins += windowHTML(skin, layout, 800, 500, `${sk[1]} / ${ly[1]} &mdash; small AH frame, 800 x 500`);
document.getElementById('stage').innerHTML = wins;

document.getElementById('links').innerHTML = SKINS.map(s => `<div class="lrow"><span>${s[1]}</span>${LAYOUTS.map(l =>
  `<a href="${url(s[0], l[0])}" class="${s[0] === skin && l[0] === layout ? 'on' : ''}">${l[1]}<code>${url(s[0], l[0])}</code></a>`).join('')}</div>`).join('');

document.title = `Desk skins - ${sk[1]} / ${ly[1]}`;
function paint() { document.querySelectorAll('.chart').forEach(drawChart); document.body.dataset.ready = '1'; }
(document.fonts && document.fonts.ready ? document.fonts.ready : Promise.resolve()).then(paint);
paint();
