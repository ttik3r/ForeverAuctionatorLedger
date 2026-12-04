/* Goblinomics Plan mockup: the Plan tab (ranked actions for a gold budget), empty states and the chores section.
   Needs ../ledger-tools/ledger.js (LT) for money, icons and names. Item names and amounts are illustrative. Amounts are copper. */
const PI = (() => {
  const { money, gain, ico, nm, esc, g } = LT;
  const CUT = 0.05, WIN = ['2 days', '7 days'];
  const NAV = ['ledger', 'plan', 'market', 'activity', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags', 'stats'];
  const LABEL = { ledger: 'Ledger', plan: 'Plan', market: 'Market', activity: 'Activity', sniper: 'Sniper', restock: 'Restock', crafts: 'Crafts', disenchant: 'Disenchant', vendor: 'Vendor', bags: 'Bags', stats: 'Stats' };
  const ACT = { buy: ['Buy to resell', 'sniper'], restock: ['Restock', 'restock'], craft: ['Craft and sell', 'crafts'] };
  const GEAR = '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-dasharray="1.9 1.6"/><circle cx="8" cy="8" r="3.4" fill="none" stroke="currentColor" stroke-width="2"/></svg>';

  // R(id, action, name, quality, qty, parts [[label, gold]], profit if sold [quick, week], sells % [quick, week], extra)
  // p[0] null = joins only in the week view.
  const R = (id, act, name, q, qty, parts, p, c, o = {}) => ({ id, act, name, q, qty, parts: parts.map(x => [x[0], g(x[1])]), p, c, ...o });
  const ROWS = [
    R('gfpp', 'craft', 'Greater Fire Protection Potion', 1, 2, [['Elemental Fire x2', 2.4], ['Sungrass x2', 1.6], ['Crystal Vial x2', 0.4]], [2.2, 2.8], [78, 90], { sold: [[7, 9], [12, 13]] }),
    R('mmp', 'buy', 'Major Mana Potion', 1, 3, [['3 at 1.5g', 4.5]], [1.6, 1.9], [88, 95], { under: 28, sold: [[7, 8], [12, 13]] }),
    R('rage', 'craft', 'Mighty Rage Potion', 1, 1, [['Firebloom x1', 1.0], ['Mountain Silversage x1', 0.95], ['Imbued Vial x1', 0.35]], [0.9, 1.2], [74, 88], { sold: [[5, 7], [9, 10]] }),
    R('mtb', 'craft', "Major Troll's Blood Potion", 1, 2, [['Mountain Silversage x2', 1.9], ['Plaguebloom x2', 1.3], ['Crystal Vial x2', 0.2]], [1.2, 1.6], [70, 85], { sold: [[4, 6], [8, 9]] }),
    R('mongoose', 'buy', 'Elixir of the Mongoose', 2, 1, [['1 at 14.2g', 14.2]], [4.2, 5.1], [82, 90], { under: 25, sold: [[6, 8], [11, 12]] }),
    R('fort', 'restock', 'Elixir of Fortitude', 2, 2, [['2 at 1.5g', 3.0]], [0.9, 1.2], [80, 90], { have: 1, target: 3, under: 10, sold: [[4, 5], [7, 8]] }),
    R('thorium', 'buy', 'Thorium Bar', 1, 1, [['1 at 0.9g', 0.9]], [0.2, 0.3], [91, 96], { under: 12, sold: [[9, 10], [14, 14]] }),
    R('mageweave', 'restock', 'Mageweave Cloth', 1, 6, [['6 at 0.23g', 1.4]], [0.3, 0.4], [93, 97], { have: 14, target: 20, under: 8, sold: [[8, 8], [13, 13]] }),
    R('runecloth', 'restock', 'Runecloth', 1, 20, [['20 at 0.5g', 10.0]], [2.4, 3.1], [90, 96], { have: 12, target: 40, under: 14, sold: [[10, 11], [15, 15]] }),
    R('mhp', 'restock', 'Major Healing Potion', 1, 4, [['4 at 2.5g', 10.0]], [1.4, 1.9], [86, 93], { have: 2, target: 6, under: 9, sold: [[6, 7], [10, 11]] }),
    R('arcanite', 'buy', 'Arcanite Bar', 2, 1, [['1 at 14.5g', 14.5]], [1.7, 2.3], [70, 84], { under: 9, sold: [[3, 5], [6, 7]] }),
    R('lotus', 'buy', 'Black Lotus', 2, 1, [['1 at 148.0g', 148.0]], [21.5, 27.0], [64, 78], { under: 14, sold: [[2, 4], [5, 6]] }),
    R('mageblood', 'craft', 'Mageblood Potion', 1, 2, [['Sungrass x4', 3.2], ['Gromsblood x2', 3.6], ['Crystal Vial x2', 0.4]], [null, 4.4], [null, 52], { sold: [null, [3, 6]] }),
    R('flask', 'craft', 'Flask of the Titans', 3, 1, [['Black Lotus x1', 60.0], ['Gromsblood x30', 28.0], ['Crystal Vial x1', 8.0]], [null, 21.0], [null, 55], { sold: [null, [4, 8]] }),
    R('lionheart', 'buy', 'Lionheart Helm', 4, 1, [['1 at 212.0g', 212.0]], [null, 41.0], [null, 38], { under: 19, sold: [null, [2, 5]] }),
  ];

  function calc(r, m) { // the row for one window, with sale value and cut derived so the breakdown adds up
    if (r.p[m] == null) return null;
    const cost = r.parts.reduce((a, x) => a + x[1], 0), sale = Math.round((g(r.p[m]) + cost) / (1 - CUT)), cut = Math.round(sale * CUT), profit = sale - cut - cost, c = r.c[m];
    return { ...r, m, cost, sale, cut, profit, chance: c, conf: c >= 80 ? 'high' : c >= 55 ? 'medium' : 'low', score: profit / cost * c / 100 };
  }
  function plan(m, amount, noScan) { // rank, then fill greedily in rank order; what does not fit goes over budget
    const rows = ROWS.map(r => calc(r, m)).filter(r => r && !(noScan && r.act === 'buy')).sort((a, b) => b.score - a.score);
    let left = g(amount); const yes = [], no = [];
    rows.forEach(r => { if (r.cost <= left) { left -= r.cost; yes.push(r); } else no.push(r); });
    return { yes, no, left };
  }
  const pct = x => Math.round(x * 100) + '%';
  const why = r => {
    const w = WIN[r.m], s = r.sold[r.m], sold = `You sold ${s[0]} of your last ${s[1]} within ${w}.`, unit = money(Math.round(r.cost / r.qty));
    if (r.act === 'buy') return `Listed at ${unit} each, ${r.under}% under its usual ${money(Math.round(r.cost / r.qty / (1 - r.under / 100)))}. ${sold}`;
    if (r.act === 'restock') return `You hold ${r.have} of your ${r.target} target. It is ${r.under}% under its usual price. ${sold}`;
    return `Reagents cost ${money(r.cost)}. ${r.qty > 1 ? r.qty + ' potions sell' : 'It sells'} for about ${money(r.sale)} on the AH. ${sold}`;
  };
  const detail = r => {
    if (!r) return '<div class="dhint">Select an action to see why it is here.</div>';
    const [label, tab] = ACT[r.act], kv = (k, v, c) => `<div class="dkv ${c || ''}"><span>${k}</span><span class="v">${v}</span></div>`;
    return `<div class="dh">${ico(r.name)}${nm(r.name, r.q)}</div>
      <div class="dsub"><span class="act ${r.act}">${label}</span> <span class="dim">&middot; x${r.qty}</span></div>
      <div class="dsec">Why</div><div class="dwhy">${why(r)}</div>
      <div class="dsec">Chance</div>${kv('Sells within ' + WIN[r.m], r.chance + '%')}${kv('Confidence', `<i class="dot ${r.conf}"></i>${r.conf}`)}
      <div class="dsec">If it sells</div>
      ${r.parts.map(p => kv(esc(p[0]), money(p[1]))).join('')}
      ${r.parts.length > 1 ? kv('Cost', money(r.cost), 'dsum') : ''}
      ${kv('Sells for', money(r.sale), r.parts.length > 1 ? '' : 'dsum')}${kv('AH cut (5%)', money(-r.cut))}
      ${kv('Profit', money(r.profit, { sign: true }) + ` <span class="dim">${pct(r.profit / r.cost)}</span>`, 'dsum tot')}
      <button class="btn dgo" data-tab="${tab}">Open in ${LABEL[tab]}</button>`;
  };
  const row = (r, n) => `<button class="pr${n ? '' : ' dim'}" data-row="${r.id}"><span class="n">${n || '-'}</span><span class="act ${r.act}">${ACT[r.act][0]}</span><span class="it">${ico(r.name)}${nm(r.name, r.q)}</span>
    <span class="rc dim">x${r.qty}</span><span class="rc">${money(r.cost)}</span><span class="rc pf">${money(r.profit, { sign: true })}</span><span class="rc">${pct(r.profit / r.cost)}</span><span class="rc">${r.chance}%</span><span class="cf"><i class="dot ${r.conf}"></i>${r.conf}</span></button>`;
  const CHORES = [['Collect mail', 'bags', '2 mails<em>1 expires in 1d</em>', gain(g(3.5))], ['Relist', 'bags', '3 expired auctions', `${money(g(0.6))} <span class="dim">deposits</span>`], ['Post', 'bags', '22 items from your bags', `<span class="dim">worth</span> ${money(g(14.8))}`]];

  function start(cfg) {
    const S = { amt: 20, m: 0, sel: null, noScan: false, chores: true, cur: 'plan' };
    const chrome = document.getElementById('chrome'), root = document.getElementById('root');
    const PAGES = [['plan.html', 'Plan', 'plan'], ['chores-a-ledger.html', 'Chores A', 'a'], ['chores-c-plan.html', 'Chores C', 'c']];
    chrome.innerHTML = `<a class="back" href="./">&larr; plan-invest</a><h1>${esc(cfg.title)}</h1>
      <div class="chrome-mods" role="group" aria-label="States"><b>Show</b>
        <label class="tog"><input type="checkbox" id="t-scan"> No Sniper scan yet</label><label class="tog"><input type="checkbox" id="t-zero"> Amount 0</label>
        ${cfg.chores ? '<label class="tog"><input type="checkbox" id="t-chores" checked> Something to do</label>' : ''}</div>
      <nav class="sw">${PAGES.map(p => `<a href="${p[0]}" class="${p[2] === cfg.id ? 'on' : ''}">${p[1]}</a>`).join('')}</nav>`;
    root.innerHTML = `<div class="win" data-skin="stone" data-mode="gob"><div class="portrait"><button class="logo" title="Goblinomics switch (on)"><img src="../bag-views/goblinomics.png" alt="Goblinomics"></button></div>
      <div class="plaque">Forever Auctionator Ledger - <span class="ttl">Plan</span></div>
      <div class="titlebar"><span class="tb-sp"></span><button class="gear" title="Settings">${GEAR}</button><button class="xbtn" title="Close">x</button></div>
      <div class="navrow"><div class="tabs">${NAV.map(id => `<button class="tab" data-tab="${id}">${LABEL[id]}</button>`).join('')}</div><div class="rng"><button class="rbtn" style="width:50px">7d<i class="chev" style="margin:0 0 2px 6px;transform:rotate(45deg)"></i></button><button class="rbtn flt">Filters</button></div></div>
      <div class="page"></div></div>`;
    const win = root.firstElementChild, page = win.querySelector('.page');
    let lastAmt = 20;

    const top = () => `<div class="ppage"><div class="ptop"><span class="lab">Invest</span><span class="amt"><input id="amt" inputmode="decimal" autocomplete="off" aria-label="Gold to invest" value="${S.amt}"><i class="coin g"></i></span>
      <span class="seg2" role="group" aria-label="Window"><button class="rbtn${S.m === 0 ? ' on' : ''}" data-m="0">Quick<em>2 days</em></button><button class="rbtn${S.m === 1 ? ' on' : ''}" data-m="1">Week<em>7 days</em></button></span>
      <span class="hint">Starts at your gold minus your reserve (1,970g on hand)</span></div>
      <div class="psum" id="sum"></div>
      <div class="pbody"><div class="lcol"><div class="pn ptable"><div class="ph">Plan</div><div class="pb pcols" id="tbl"></div></div>
        ${cfg.chores && S.chores ? `<div class="pn chores"><div class="ph">Chores</div>${CHORES.map(c => `<button class="ch-row" data-tab="${c[1]}"><span class="mname">${c[0]}</span><span class="tx">${c[2]}</span><span class="rt">${c[3]}</span><i class="go"></i></button>`).join('')}</div>` : ''}</div>
        <div class="pn dpanel"><div class="ph">Details</div><div class="pb" id="det"></div></div></div></div>`;

    const update = () => {
      const sum = page.querySelector('#sum'), tbl = page.querySelector('#tbl'), det = page.querySelector('#det'); if (!sum) return;
      const keep = tbl.querySelector('.pt-body') ? tbl.querySelector('.pt-body').scrollTop : 0;
      const p = plan(S.m, S.amt, S.noScan), all = p.yes.concat(p.no);
      if (S.sel && !all.some(r => r.id === S.sel)) S.sel = null;
      const banner = S.noScan ? `<div class="banner">Scan the AH in Sniper to find buys<button class="btn" data-tab="sniper">Open Sniper</button></div>` : '';
      sum.className = 'psum';
      if (!(S.amt > 0)) {
        sum.classList.add('msg'); sum.textContent = 'Type how much gold to invest.';
        tbl.innerHTML = banner + '<div class="pempty">Type how much gold to invest.</div>';
      } else if (!p.yes.length) {
        sum.classList.add('msg'); sum.innerHTML = `Nothing fits ${money(g(S.amt))}. The cheapest action costs ${money(Math.min(...p.no.map(r => r.cost)))}.`;
        tbl.innerHTML = banner + head() + `<div class="pt-body" data-scroll>${overRows(p)}</div>`;
      } else {
        const inn = p.yes.reduce((a, r) => a + r.cost, 0), exp = p.yes.reduce((a, r) => a + r.profit * r.chance / 100, 0);
        sum.innerHTML = `<span><b>${money(inn)}</b> in</span><span class="arrow">&rarr;</span><span><b>${money(Math.round(inn + exp))}</b> back within ${WIN[S.m]}</span><span class="sep">&middot;</span><span class="big">${money(Math.round(exp), { sign: true })} (${pct(exp / inn)})</span><span class="sep">&middot;</span><span>${p.yes.length} action${p.yes.length > 1 ? 's' : ''}</span><span class="note">Expected: each profit weighted by its chance to sell</span>`;
        tbl.innerHTML = banner + head() + `<div class="pt-body" data-scroll>${p.yes.map((r, i) => row(r, i + 1)).join('')}${overRows(p)}</div>`;
      }
      const body = tbl.querySelector('.pt-body'); if (body) body.scrollTop = keep;
      mark(); det.innerHTML = detail(all.find(r => r.id === S.sel));
    };
    const head = () => '<div class="pt-head"><span>#</span><span>Action</span><span>Item</span><span class="rc">Qty</span><span class="rc">Cost</span><span class="rc">Profit</span><span class="rc">Return</span><span class="rc">Sells</span><span>Confidence</span></div>';
    const overRows = p => p.no.length ? `<div class="over">Over budget <em>${p.no.length} more, needs ${money(Math.min(...p.no.map(r => r.cost)))} or more</em></div>` + p.no.map(r => row(r, 0)).join('') : '';
    const mark = () => page.querySelectorAll('[data-row]').forEach(b => b.classList.toggle('sel', b.dataset.row === S.sel));

    const draw = () => {
      win.dataset.cur = S.cur; win.querySelector('.ttl').textContent = LABEL[S.cur];
      win.querySelectorAll('.tab').forEach(t => t.classList.toggle('on', t.dataset.tab === S.cur));
      if (S.cur === 'plan') { page.innerHTML = top(); update(); }
      else page.innerHTML = `<div class="stub"><h2>${LABEL[S.cur]}</h2><p>This page is not part of the mockup and stays as it is today.</p><button class="btn" data-tab="plan">Back to Plan</button></div>`;
    };
    win.addEventListener('click', e => {
      const t = e.target.closest('[data-tab]'); if (t) { S.cur = t.dataset.tab; draw(); return; }
      const m = e.target.closest('[data-m]'); if (m) { S.m = +m.dataset.m; page.querySelectorAll('[data-m]').forEach(b => b.classList.toggle('on', +b.dataset.m === S.m)); update(); return; }
      const r = e.target.closest('[data-row]'); if (r) { S.sel = r.dataset.row; mark(); update(); }
    });
    win.addEventListener('input', e => {
      if (e.target.id !== 'amt') return;
      const v = parseFloat(e.target.value.replace(/[,\sg]/gi, '')); S.amt = v > 0 ? v : 0; lastAmt = S.amt || lastAmt;
      chrome.querySelector('#t-zero').checked = !S.amt; update();
    });
    chrome.addEventListener('change', e => {
      const id = e.target.id;
      if (id === 't-scan') { S.noScan = e.target.checked; update(); }
      if (id === 't-zero') { S.amt = e.target.checked ? 0 : (lastAmt || 20); const i = page.querySelector('#amt'); if (i) i.value = S.amt; update(); }
      if (id === 't-chores') { S.chores = e.target.checked; draw(); }
    });
    draw();
  }
  return { start };
})();
