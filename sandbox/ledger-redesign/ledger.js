/* Ledger page redesign: count all gold, not only the AH. Sample data, the Classic window in Ledger or Goblinomics mode, the page, and the four variants.
   Item names and amounts are illustrative (AH numbers follow the 2026-12-07 screenshot). Amounts are copper. */
const LR = (() => {
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const coin = k => `<i class="coin ${k}"></i>`;
  function money(c, o = {}) { // as the addon's CoinsShort: 100g+ whole, 1g+ one decimal, below 1g silver and copper
    const a = Math.abs(Math.round(c));
    const sign = o.sign ? (c < 0 ? '-' : '+') : (c < 0 ? '-' : '');
    let s;
    if (a >= 1000000) s = Math.round(a / 10000).toLocaleString('en-US') + coin('g');
    else if (a >= 10000) s = (a / 10000).toFixed(1) + coin('g');
    else if (a >= 100) s = Math.floor(a / 100) + coin('s') + (a % 100 ? ' ' + (a % 100) + coin('c') : '');
    else s = a + coin('c');
    const cls = o.tone ? (c > 0 ? 'pos' : c < 0 ? 'neg' : 'z') : (o.cls || '');
    return `<span class="m${cls ? ' ' + cls : ''}">${sign}${s}</span>`;
  }
  const g = n => Math.round(n * 10000);
  const gain = c => money(c, { sign: true, tone: true });
  const hash = s => { let h = 0; for (const c of s) h = (h * 31 + c.charCodeAt(0)) >>> 0; return h; };
  const ico = n => `<i class="ico" style="--h:${hash(n) % 360}"></i>`;
  const nm = (n, q) => `<span class="nm q${q || 1}">${esc(n)}</span>`;
  const pct = (a, b) => b ? Math.round((a - b) / Math.abs(b) * 100) : 0;

  // ----- daily series, 60 days ending 12/07 (index 59 = today). AH and other gold (vendor, quests, loot, repairs, travel). -----
  const N = 60;
  const rnd = (() => { let s = 7; return () => (s = (s * 16807) % 2147483647) / 2147483647; })();
  const fill = (lo, hi) => Array.from({ length: N }, () => lo + rnd() * (hi - lo));
  const fit = (arr, from, to, total) => { const s = arr.slice(from, to).reduce((a, b) => a + b, 0); for (let i = from; i < to; i++) arr[i] = arr[i] * total / s; };
  const AH = fill(-0.4, 5.5), OTH = fill(-0.2, 1.4);
  AH.splice(53, 7, 3.4, 4.0, 2.6, 5.1, 6.2, 0.405, 0.195); fit(AH, 30, 53, 60.6); fit(AH, 0, 30, 71.0);
  OTH.splice(53, 7, 0.8, 1.4, 0.3, 1.1, 0.9, 0.81, 1.09); fit(OTH, 30, 53, 13.3); fit(OTH, 0, 30, 15.2);
  const sum = (a, f, t) => a.slice(f, t).reduce((x, y) => x + y, 0);
  const DAY = i => { const d = new Date(2026, 11, 7 - (N - 1 - i)); return `${d.getMonth() + 1}/${String(d.getDate()).padStart(2, '0')}`; };
  const series = scope => scope === 'ah' ? AH : AH.map((v, i) => v + OTH[i]);
  function figures(scope) {
    const s = series(scope);
    return {
      today: g(s[59]), yday: g(s[58]),
      week: g(sum(s, 53, 60)), pweek: g(sum(s, 46, 53)),
      net: g(sum(s, 30, 60)), pnet: g(sum(s, 0, 30)),
    };
  }
  const OTHER_SPLIT = { // other gold by source: today, 7d, 30d (gold)
    today: [['vendor', 1.2], ['loot', 0.31], ['repair', -0.42]],
    week: [['vendor', 2.9], ['quest', 2.6], ['loot', 1.8], ['repair', -0.9]],
    net: [['vendor', 7.5], ['quest', 12.4], ['loot', 6.8], ['repair', -3.9], ['travel', -3.1]],
  };
  const SOURCES = [ // 30 days, in / out per source (gold), for the D panel and the B/C source strip
    { key: 'ah', label: 'Auction House', inn: 104, out: 21.5 },
    { key: 'quest', label: 'Questing', inn: 12.4, out: 0 },
    { key: 'vendor', label: 'Vendors', inn: 9.6, out: 2.1 },
    { key: 'loot', label: 'Looting', inn: 6.8, out: 0 },
    { key: 'repair', label: 'Repairs', inn: 0, out: 3.9 },
    { key: 'travel', label: 'Taxis + trainers', inn: 0, out: 3.1 },
  ];
  const SRC_LABEL = { ah: 'AH', vendor: 'Vendors', quest: 'Quests', loot: 'Loot', repair: 'Repairs', travel: 'Taxis + trainers' };

  // ----- static sections -----
  const NETWORTH = [['Aldric', 51.1, 15.7, 3.1, 0, 0.04, 70], ['Brynna', 44.7, 6.1, 1.2, 0.52, 0.24, 52.8], ['Cassie', 26.1, 0.3, 0.23, 1.3, 0.16, 28.2]];
  const NW_TOTAL = [122, 22.1, 4.5, 1.9, 0.45, 151];
  const AH_ROWS = [
    ['3m ago', 'Sold', 'Longjaw Mud Snapper', 'x20', 487, 1], ['7m ago', 'Posted', 'Torn Bear Pelt', 'x2', -43, 1], ['7m ago', 'Posted', 'Peacebloom', 'x1', -1, 1],
    ['7m ago', 'Posted', 'Wool Cloth', 'x7', -11, 1], ['7m ago', 'Posted', 'Boar Ribs', 'x4', -12, 1], ['7m ago', 'Posted', 'Bolt of Woolen Cloth', 'x1', -5, 1],
    ['7m ago', 'Posted', 'Raw Bristle Whisker Catfish', 'x14', -16, 1], ['7m ago', 'Posted', 'Mageweave Cloth', 'x2', -25, 1],
    ['1h ago', 'Sold', 'Silk Cloth', 'x20', g(3.1), 1], ['2h ago', 'Expired', 'Scarlet Gauntlets', 'x1', -g(0.12), 2],
  ];
  const OTHER_ROWS = [ // [index to insert before, row]
    [0, ['1m ago', 'Vendor', 'Broken Fang + 9 more', 'x23', g(1.2), 0]],
    [1, ['4m ago', 'Loot', 'Defias Pillager', '', 31, -1]],
    [1, ['5m ago', 'Repair', 'Repair x3', '', -42, -1]],
    [9, ['1h ago', 'Quest', 'The Defias Brotherhood', '', g(0.45), -1]],
  ];
  const KCLS = { Sold: 'sold', Posted: 'post', Expired: 'exp', Vendor: 'oth', Loot: 'oth', Repair: 'oth', Quest: 'oth' };
  function activityRows(scope) {
    const rows = AH_ROWS.slice();
    if (scope !== 'ah') [...OTHER_ROWS].reverse().forEach(([i, r]) => rows.splice(i, 0, r));
    return rows;
  }
  const TOOLS = [
    ['To do', 'collect 3 mails (first expires in 2d) - relist 8 - post 2', money(g(12.4))],
    ['Sniper', '3 buys from the last scan', `<em>best</em>${gain(g(4.2))}`],
    ['Restock', '5 items below stock', `<em>to refill</em>${money(g(3.8))}`],
    ['Crafts', 'Bolt of Woolen Cloth', `${gain(g(0.11))}<em class="r">each</em>`],
    ['Vendor', '13 bag items worth more to a vendor', gain(g(0.94))],
    ['Bags', 'In bags at the best way each', money(g(4.7))],
  ];

  // ----- builders -----
  function tiles(cfg) {
    const { scope, split, mode } = cfg, f = figures(scope), other = scope === 'ah' ? figures('all') : figures('ah');
    const cmp = (a, b, what) => `${money(a - b, { sign: true })}${b ? ` (${pct(a, b) > 0 ? '+' : ''}${pct(a, b)}%)` : ''} vs ${what}`;
    const splitLine = key => {
      if (!split) return '';
      if (scope === 'ah') return `<div class="ts2"><em>All gold</em> ${gain(other[key])} <span class="dim">(+${money(g(OTHER_SPLIT[key].reduce((a, r) => a + r[1], 0)))} other)</span></div>`;
      return `<div class="ts2"><em>AH</em> ${gain(other[key])} <span class="sep">-</span> <em>other</em> ${gain(f[key] - other[key])}</div>`;
    };
    const lbl = (t, extra) => `<div class="tl">${t}${extra ? `<span class="scope">${extra}</span>` : ''}</div>`;
    const tag = cfg.scopeTag ? (scope === 'ah' ? 'AH' : 'All gold') : '';
    return `<div class="tiles${split ? ' tall' : ''}">
      <div class="tile">${lbl('Today', tag)}<div class="tv">${gain(f.today)}</div><div class="ts">${cmp(f.today, f.yday, 'yesterday')}</div>${splitLine('today')}</div>
      <div class="tile">${lbl('This week', tag)}<div class="tv">${gain(f.week)}</div><div class="ts">${cmp(f.week, f.pweek, 'prev week')}</div>${splitLine('week')}</div>
      <div class="tile">${lbl('Net - 30 days', tag)}<div class="tv">${gain(f.net)}</div><div class="ts">${cmp(f.net, f.pnet, 'prev 30d')}</div>${splitLine('net')}</div>
      <div class="tile">${lbl('On the AH')}<div class="tv plain">${money(g(5.1))}</div><div class="ts">13 postings, <span class="neg">8 expire in 2h</span></div></div>
      <div class="tile w13">${lbl('Change this week - 30 days')}<div class="tv plain">${money(19)}/week</div><div class="ts"><span class="neg">Stop posting</span> <span class="nm q2">Moss Agate</span></div></div>
    </div>`;
  }
  const waterfall = () => `<span>Gross ${money(g(104))}</span>-<span>Cut ${money(g(5.3))}</span>-<span>Deposits ${money(g(1.5))}</span>-<span>Bought ${money(g(14.9))}</span>-<span>Fees ${money(1632)}</span>=`;
  function sumline(cfg) {
    const { scope } = cfg;
    if (cfg.noSumline) return '';
    if (scope === 'ah') {
      const tail = cfg.otherTail ? `<span class="oth-tail"><span class="dim">+</span> <span>other gold ${gain(g(19.7))}</span> <span class="dim">=</span> <span>all ${money(g(102.2))}</span><i class="go"></i></span>` : '';
      return `<button class="sumline" data-go="stats" title="Opens Stats > Money">30 days:${waterfall()}<span>${cfg.otherTail ? 'AH net' : 'Net'} <b class="pos">${money(g(82.5))}</b></span>${tail}</button>`;
    }
    const parts = OTHER_SPLIT.net.map(([k, v]) => `<span class="src s-${k}"><i class="dot"></i>${SRC_LABEL[k]} ${gain(g(v))}</span>`).join('');
    return `<button class="sumline" data-go="stats" title="AH: gross 104g - cut 5.3g - deposits 1.5g - bought 14.9g - fees 16s 32c. Opens Stats > Money">30 days:<span class="src s-ah"><i class="dot"></i>AH ${gain(g(82.5))}</span>${parts}<span>=</span><span>Net <b class="pos">${money(g(102.2))}</b></span></button>`;
  }
  function toolsCard(cfg) {
    if (cfg.mode !== 'gob') return '';
    return `<div class="pn tools"><div class="ph">From your tools</div><div class="pb">${TOOLS.map(t => `<button class="tl-line"><span class="mname">${t[0]}</span><span class="tx">${t[1]}</span><span class="rt">${t[2]}</span><i class="go"></i></button>`).join('')}</div></div>`;
  }
  function networth() {
    const c = v => v ? money(g(v)) : '<span class="dim">-</span>';
    return `<div class="pn nw"><div class="ph">Net worth</div><div class="pb"><table>
      <thead><tr><th></th><th>Cash</th><th class="opt">Mats</th><th class="opt">Gear</th><th class="opt">Cons</th><th class="opt">Other</th><th>Total</th></tr></thead>
      <tbody>${NETWORTH.map(r => `<tr><td class="who">${r[0]}</td><td>${c(r[1])}</td><td class="opt">${c(r[2])}</td><td class="opt">${c(r[3])}</td><td class="opt">${c(r[4])}</td><td class="opt">${c(r[5])}</td><td>${c(r[6])}</td></tr>`).join('')}</tbody>
      <tfoot><tr class="stock"><td colspan="7">Stock ${money(g(4.7))} (cost ${money(g(5.9))}, 24 of 126 items) - ~13 days to turn</td></tr>
      <tr><td class="who">Total</td>${NW_TOTAL.map((v, i) => `<td${i > 0 && i < 5 ? ' class="opt"' : ''}>${c(v)}</td>`).join('')}</tr></tfoot></table></div></div>`;
  }
  function chart(cfg) {
    const { scope } = cfg, from = 30, W = 400, top = 8, mid = 66, b0 = 102, bh = 22;
    const ah = AH.slice(from), all = series('all').slice(from), main = scope === 'ah' ? ah : all;
    const cum = a => { let c = 0; return a.map(v => c += v); };
    const C = cum(main), CA = cum(all), max = Math.max(...CA, ...C) * 1.08, n = main.length;
    const x = i => (i + .5) * W / n, y = v => mid - Math.max(0, v) / max * (mid - top);
    const path = a => a.map((v, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)} ${y(v).toFixed(1)}`).join(' ');
    const bmax = Math.max(...all.map(Math.abs)), bw = W / n * .62;
    const bars = ah.map((v, i) => {
      const hA = Math.abs(v) / bmax * bh, o = OTH[from + i], hO = Math.abs(o) / bmax * bh, bx = (x(i) - bw / 2).toFixed(1);
      let s = `<rect x="${bx}" y="${(v >= 0 ? b0 - hA : b0).toFixed(1)}" width="${bw.toFixed(1)}" height="${hA.toFixed(1)}" fill="${v >= 0 ? '#3fae5c' : '#c85a4e'}"/>`;
      if (scope !== 'ah') s += `<rect x="${bx}" y="${(v >= 0 && o >= 0 ? b0 - hA - hO : o >= 0 ? b0 - hO : b0).toFixed(1)}" width="${bw.toFixed(1)}" height="${hO.toFixed(1)}" fill="#4f8fd0"/>`;
      return s;
    }).join('');
    const ghost = cfg.ghostAll && scope === 'ah' ? `<path d="${path(CA)}" fill="none" stroke="#7fb0e0" stroke-width="1.2" stroke-dasharray="3 3" vector-effect="non-scaling-stroke"/>` : '';
    const legend = scope !== 'ah' ? `<span class="lg"><i style="background:#3fae5c"></i>AH <i style="background:#4f8fd0"></i>Other</span>`
      : ghost ? `<span class="lg"><i class="dash"></i>All gold ${money(g(sum(series('all'), 30, 60)))}</span>` : '';
    const total = g(C[n - 1]);
    return `<div class="pn curve"><div class="ph">Profit curve - 30 days<span class="sp"></span>${legend}<span class="r">${gain(total)}</span></div><div class="pb"><div class="chart">
      <svg viewBox="0 0 ${W} 112" preserveAspectRatio="none" role="img" aria-label="Profit curve, 30 days">
        <path d="M0 ${y(max / 3)} H${W} M0 ${y(max * 2 / 3)} H${W} M0 ${mid} H${W}" stroke="rgba(255,255,255,.08)" stroke-width="1" vector-effect="non-scaling-stroke"/>
        <path d="${path(C)} L${x(n - 1).toFixed(1)} ${mid} L${x(0).toFixed(1)} ${mid} Z" fill="rgba(150,130,40,.28)"/>
        ${ghost}<path d="${path(C)}" fill="none" stroke="#5fd678" stroke-width="1.6" vector-effect="non-scaling-stroke"/>
        <path d="M0 ${b0} H${W}" stroke="rgba(255,255,255,.12)" stroke-width="1" vector-effect="non-scaling-stroke"/>${bars}</svg>
      <div class="ax"><span>${DAY(from)}</span><span>${DAY(from + 15)}</span><span>${DAY(59)}</span></div></div></div></div>`;
  }
  const MOVERS = `<div class="wl"><div><div class="slab">Top winners - 30 days</div>
      <div class="r"><span class="nm q2">Frilled Lichen</span>${gain(g(9))}</div><div class="r">${nm('Silk Cloth')}${gain(g(6.3))}</div><div class="r"><span class="nm q3">Scarlet Gauntlets</span>${gain(g(4.2))}</div></div>
    <div><div class="slab l">Top losers - 30 days</div>
      <div class="r">${nm('Raw Brilliant Smallfish')}${money(-2860, { tone: true })}</div><div class="r"><span class="nm q2">Moss Agate</span>${money(-2663, { tone: true })}</div><div class="r">${nm('Iron Ore')}${money(-2628, { tone: true })}</div></div></div>`;
  function login(cfg) {
    const { scope } = cfg;
    const line = scope === 'ah'
      ? `<div class="line">${gain(487)}<span>1 sold, 0 expired (${money(0)} lost)</span></div>`
      : `<div class="line">${gain(g(1.14))}<span>1 sold, 0 expired</span></div><div class="line ln2">AH ${gain(487)} <span class="dim">-</span> vendor ${gain(g(1.2))} <span class="dim">-</span> loot ${gain(31)} <span class="dim">-</span> repairs ${money(-42, { tone: true })}</div>`;
    const other = cfg.otherLine ? `<button class="oline" data-go="stats"><span class="slab">Other gold - 30 days</span><span>${gain(g(19.7))}</span><span class="dim">quests ${money(g(12.4))}, vendors ${money(g(7.5))}, loot ${money(g(6.8))}</span><i class="go"></i></button>` : '';
    const loginNote = cfg.loginOther && scope === 'ah' ? `<div class="line ln2"><span class="dim">Other gold</span>${gain(g(1.14))}<span class="dim">vendor, loot, repairs</span></div>` : '';
    return `<div class="pn side"><div class="ph">${cfg.todayPanel ? 'Today' : 'Since last login'}<span class="sp"></span>${cfg.todayPanel ? '' : '<span class="more-l">2h 10m ago</span>'}</div><div class="pb">
      ${line}${loginNote}<div class="goal"><span>No gold goal</span><span class="sp"></span><span class="btn sm">Set gold goal</span></div>${MOVERS}${other}</div></div>`;
  }
  function sourcesPanel() {
    const max = Math.max(...SOURCES.map(s => Math.max(s.inn, s.out)));
    const tin = SOURCES.reduce((a, s) => a + s.inn, 0), tout = SOURCES.reduce((a, s) => a + s.out, 0);
    return `<div class="pn side srcs"><div class="ph">Where gold came from - 30 days<span class="sp"></span><span class="more-l">Stats &rsaquo;</span></div><div class="pb">
      <div class="sh"><span></span><span>In</span><span></span><span>Out</span><span>Net</span></div>
      ${SOURCES.map(s => `<button class="srow" data-go="stats"><span class="sl"><i class="dot s-${s.key}"></i>${s.label}</span><span class="m2">${s.inn ? money(g(s.inn)) : '<span class="dim">-</span>'}</span>
        <span class="bars"><i class="bi" style="width:${(s.inn / max * 50).toFixed(1)}%"></i><i class="bo" style="width:${(s.out / max * 50).toFixed(1)}%"></i></span>
        <span class="m2">${s.out ? money(-g(s.out)) : '<span class="dim">-</span>'}</span><span class="m2">${gain(g(s.inn - s.out))}</span></button>`).join('')}
      <div class="srow tot"><span class="sl">Total</span><span class="m2">${money(g(tin))}</span><span></span><span class="m2">${money(-g(tout))}</span><span class="m2">${gain(g(tin - tout))}</span></div>
      <div class="recon" title="Mail taken before login, events hidden by addon restrictions">Gold on hand ${gain(g(103.0))}, ${money(g(0.8))} not explained</div></div></div>`;
  }
  function recent(cfg) {
    const rows = activityRows(cfg.scope);
    const head = cfg.scope === 'ah' && cfg.mode === 'gob' && cfg.labelAH ? 'Recent AH activity' : 'Recent activity';
    return `<div class="pn recent"><div class="ph">${head}<span class="sp"></span><span class="more-l">All activity &rsaquo;</span></div><div class="pb">
      ${rows.map(r => `<div class="ar"><span class="ago">${r[0]}</span><span class="kind ${KCLS[r[1]]}">${r[1]}</span>${r[5] >= 0 ? ico(r[2]) : `<i class="ico none"></i>`}<span class="an">${r[5] >= 0 ? nm(r[2], r[5]) : `<span class="src-n">${esc(r[2])}</span>`}</span><span class="qt">${r[3]}</span><span class="am">${gain(r[4])}</span></div>`).join('')}
    </div></div>`;
  }
  function page(cfg) {
    const side = cfg.sources ? sourcesPanel() : login(cfg);
    return `<div class="lpage">
      <div class="lsearch">Search any item for its price and your history...<span class="go-b">&gt;</span></div>
      ${tiles(cfg)}${sumline(cfg)}${toolsCard(cfg)}
      <div class="mid">${networth()}${chart(cfg)}${side}</div>
      ${recent(cfg)}
    </div>`;
  }

  // ----- the four variants: given the mode and the page state, the page config -----
  const DEFAULT_SCOPE = { ledger: 'all', gob: 'ah' };
  const V = {
    a: { title: 'A: today (AH only in both modes)', cfg: mode => ({ mode, scope: 'ah' }) },
    b: { title: 'B: All gold | AH switch, default per mode', switch: true,
      cfg: (mode, st) => ({ mode, scope: st.scope[mode], scopeTag: true, otherTail: false }) },
    c: { title: 'C: the mode picks the headline, the other figure underneath', cfg: mode => mode === 'gob'
      ? { mode, scope: 'ah', split: true, otherTail: true, ghostAll: true, labelAH: true, loginOther: true }
      : { mode, scope: 'all', split: true } },
    d: { title: 'D: a "Where gold came from" panel (chosen)', cfg: mode => ({ mode, scope: 'all', sources: true, noSumline: true }) },
  };

  // ----- window + chrome -----
  const NAV = { ledger: ['ledger', 'activity', 'market', 'bags', 'stats'], gob: ['ledger', 'plan', 'market', 'activity', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags', 'stats'] };
  const LABEL = { ledger: 'Ledger', plan: 'Plan', market: 'Market', activity: 'Activity', sniper: 'Sniper', restock: 'Restock', crafts: 'Crafts', disenchant: 'Disenchant', vendor: 'Vendor', bags: 'Bags', stats: 'Stats' };
  const GEAR = '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-dasharray="1.9 1.6"/><circle cx="8" cy="8" r="3.4" fill="none" stroke="currentColor" stroke-width="2"/></svg>';
  const FILES = { a: 'a-today.html', b: 'b-switch.html', c: 'c-headline.html', d: 'd-sources.html' };

  function start(id) {
    const v = V[id];
    const hs = () => new URLSearchParams(location.hash.slice(1));
    const st = { mode: hs().get('mode') === 'gob' ? 'gob' : 'ledger', size: hs().get('size') === 'min' ? 'min' : 'wide', scope: { ...DEFAULT_SCOPE }, cur: 'ledger' };
    const chrome = document.getElementById('chrome'), root = document.getElementById('root');
    const keep = () => { const p = new URLSearchParams(); if (st.mode === 'gob') p.set('mode', 'gob'); if (st.size === 'min') p.set('size', 'min'); const s = p.toString(); return s ? '#' + s : ''; };
    const chromeHTML = () => `<a class="back" href="./">&larr; ledger-redesign</a><h1>${esc(v.title)}</h1>
      <div class="seg"><b>Mode</b><button data-mode="ledger" class="${st.mode === 'ledger' ? 'on' : ''}">Ledger</button><button data-mode="gob" class="${st.mode === 'gob' ? 'on' : ''}">Goblinomics</button></div>
      <div class="seg"><b>Window</b><button data-size="wide" class="${st.size === 'wide' ? 'on' : ''}">1100 x 640</button><button data-size="min" class="${st.size === 'min' ? 'on' : ''}">840 x 498 (min)</button></div>
      <nav class="sw">${Object.keys(V).map(k => `<a href="${FILES[k]}${keep()}" class="${k === id ? 'on' : ''}">${k.toUpperCase()}</a>`).join('')}</nav>`;
    const draw = () => {
      chrome.innerHTML = chromeHTML();
      history.replaceState(null, '', location.pathname + keep());
      const nav = NAV[st.mode];
      if (!nav.includes(st.cur)) st.cur = 'ledger';
      const cfg = v.cfg(st.mode, st);
      const sw = v.switch && st.cur === 'ledger' ? `<div class="scopesw" role="group" aria-label="Count"><button class="rbtn${cfg.scope === 'all' ? ' on' : ''}" data-scope="all">All gold</button><button class="rbtn${cfg.scope === 'ah' ? ' on' : ''}" data-scope="ah">AH</button></div>` : '';
      root.innerHTML = `<div class="win${st.size === 'min' ? ' min' : ''}" data-skin="classic" data-mode="${st.mode}">
        <div class="portrait"><button class="logo" data-mode-toggle title="Goblinomics switch (${st.mode === 'gob' ? 'on' : 'off'})"><img src="../bag-views/goblinomics.png" alt="Goblinomics"></button></div>
        <div class="plaque">Forever Auctionator Ledger - ${LABEL[st.cur]}</div>
        <div class="titlebar"><span class="tb-sp"></span><span class="cash">${money(g(122))}</span><button class="gear" title="Settings">${GEAR}</button><button class="xbtn" title="Close">x</button></div>
        <div class="navrow"><div class="tabs">${nav.map(t => `<button class="tab${t === st.cur ? ' on' : ''}" data-tab="${t}">${LABEL[t]}</button>`).join('')}</div>
          <div class="rng">${sw}<button class="rbtn">30d</button><button class="rbtn flt">Filters</button></div></div>
        <div class="page">${st.cur === 'ledger' ? page(cfg) : `<div class="stub"><h2>${LABEL[st.cur]}</h2><p>Not part of this mockup; it stays as it is today.</p><button class="btn" data-tab="ledger">Back to Ledger</button></div>`}</div></div>`;
      document.querySelectorAll('[data-note]').forEach(n => n.hidden = n.dataset.note !== st.mode);
      document.querySelector('.stage').classList.toggle('min', st.size === 'min');
    };
    document.addEventListener('click', e => {
      const t = e.target.closest('[data-tab],button[data-mode],[data-size],[data-scope],[data-mode-toggle],[data-go]');
      if (!t) return;
      if (t.dataset.tab) st.cur = t.dataset.tab;
      else if (t.dataset.go) st.cur = t.dataset.go;
      else if (t.dataset.mode) st.mode = t.dataset.mode;
      else if (t.dataset.size) st.size = t.dataset.size;
      else if (t.dataset.scope) st.scope[st.mode] = t.dataset.scope;
      else if ('modeToggle' in t.dataset) { st.mode = st.mode === 'gob' ? 'ledger' : 'gob'; st.cur = 'ledger'; }
      draw();
    });
    window.addEventListener('hashchange', () => { const p = hs(); st.mode = p.get('mode') === 'gob' ? 'gob' : 'ledger'; st.size = p.get('size') === 'min' ? 'min' : 'wide'; draw(); });
    draw();
  }
  return { start };
})();
