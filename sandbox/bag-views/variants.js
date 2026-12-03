/* The Bags page of each variant. Navigation, skins and the window come from bag.js. */
const BagViews = (() => {
  const { ITEMS, G, WAYS, WAY, GRAND, UNITS, TYPES, SKIPPED, share, flatWay, groupTypes, byTotal, money, icon, nameHTML, pill, itemRow, chev, skipNote, headLine, esc } = Bag;
  const fold = (ctl, key) => { const c = ctl.s.collapsed; c.has(key) ? c.delete(key) : c.add(key); return true; };
  const foot = extra => `<div class="foot"><span>${skipNote()}</span>${extra || ''}</div>`;

  // ---------- Today: the current list, for comparison ----------
  const today = {
    id: '0-', title: 'Today: the current Bags list', init: {},
    render(ctl) {
      const rows = G;
      const body = WAYS.filter(w => rows[w].items.length).map(w => {
        const g = rows[w], flat = flatWay(g);
        return `<div class="irow gh"><span class="iname w-${w}">${WAY[w].label} <span class="dim">&middot; ${g.units}</span></span><span class="iamt gold">${money(g.total)}</span></div>` +
          (flat ? g.items.map(i => itemRow(i)).join('') : g.types.map(t => `<div class="irow sh"><span class="iname">${esc(t.type)} <span class="dim">&middot; ${t.units}</span></span><span class="iamt">${money(t.total)}</span></div>` + t.items.map(i => itemRow(i, { indent: true })).join('')).join(''));
      }).join('');
      return `<div class="list-head">${headLine()}</div><div class="scroll" data-scroll>${body}</div>${foot()}`;
    },
  };

  // ---------- A: one column per sell way ----------
  const colA = (ctl, w) => {
    const g = G[w], s = ctl.s;
    let body;
    if (!g.items.length) body = '<div class="empty">Nothing sells best this way.</div>';
    else if (flatWay(g)) body = g.items.map(i => itemRow(i)).join('');
    else body = g.types.map(t => {
      const k = w + ':' + t.type, open = !s.collapsed.has(k);
      return `<button class="sub" data-act="fold" data-key="${k}" aria-expanded="${open}">${chev(open)}<span class="sl">${esc(t.type)} <em>&middot; ${t.units}</em></span><span class="sa">${money(t.total)}</span></button>` + (open ? t.items.map(i => itemRow(i, { indent: true })).join('') : '');
    }).join('');
    return `<section class="col w-${w}${s.way === w ? ' cur' : ''}"><header class="chd"><span class="wn">${WAY[w].label}</span><span class="wu">&middot; ${g.units}</span><span class="wt">${money(g.total)}<em>${share(g.total)}%</em></span></header><div class="cbody" data-scroll>${body}</div></section>`;
  };
  const A = {
    id: 'a-', title: 'A: one column per sell way', init: { way: 'ah' },
    render(ctl) {
      const tabs = WAYS.map(w => `<button class="wtab w-${w}${ctl.s.way === w ? ' on' : ''}" data-act="way" data-w="${w}"><span>${WAY[w].short}</span><em>${G[w].units}</em>${money(G[w].total)}</button>`).join('');
      return `<div class="list-head">${headLine()}</div><div class="wtabs">${tabs}</div><div class="cols">${WAYS.map(w => colA(ctl, w)).join('')}</div>${foot()}`;
    },
    act(n, el, ctl) { if (n === 'fold') return fold(ctl, el.dataset.key); if (n === 'way') { ctl.s.way = el.dataset.w; return true; } },
  };

  // ---------- B: sortable table ----------
  const SORT = { name: i => i.name.toLowerCase(), type: i => i.type, n: i => i.n, best: i => WAYS.indexOf(i.best), ah: i => i.val.ah == null ? -1 : i.val.ah,
    vendor: i => i.val.vendor, de: i => i.val.de == null ? -1 : i.val.de, total: i => i.total };
  const COLS = [['name', 'Item', 'c-item'], ['type', 'Type', 'c-type'], ['n', 'Qty', 'c-n r'], ['best', 'Best way', 'c-best'], ['ah', 'AH', 'c-v r'], ['vendor', 'Vendor', 'c-v r'], ['de', 'Disenchant', 'c-v r'], ['total', 'Total', 'c-tot r']];
  const rowB = it => {
    const v = w => it.val[w] == null ? '<span class="m z">n/a</span>' : money(it.val[w]);
    return `<div class="tr" data-item="${it.id}"><span class="c-item">${icon(it)}<span class="nm q${it.q}">${esc(it.name)}</span></span><span class="c-type">${esc(it.type)}</span><span class="c-n r">${it.n}</span><span class="c-best">${pill(it.best)}</span>` +
      WAYS.map(w => `<span class="c-v r${w === it.best ? ' bst' : ''}">${v(w)}</span>`).join('') + `<span class="c-tot r">${money(it.total)}</span></div>`;
  };
  const B = {
    id: 'b-', title: 'B: sortable table with filters', init: { way: 'all', type: 'all', group: true, sort: { k: 'total', d: -1 } },
    render(ctl) {
      const s = ctl.s, inWay = i => s.way === 'all' || i.best === s.way;
      const rows = ITEMS.filter(i => inWay(i) && (s.type === 'all' || i.type === s.type));
      const val = SORT[s.sort.k], d = s.sort.d;
      const cmp = (a, b) => { const x = val(a), y = val(b); return (typeof x === 'string' ? x.localeCompare(y) : x - y) * d || byTotal(a, b); };
      const wayChip = (w, label, n) => `<button class="chip${s.way === w ? ' on' : ''}" data-act="way" data-w="${w}">${label}<em>${n}</em></button>`;
      const counts = t => ITEMS.filter(i => inWay(i) && (t === 'all' || i.type === t)).length;
      const typeChips = ['all', ...TYPES.map(t => t.type)].map(t => `<button class="chip${s.type === t ? ' on' : ''}" data-act="type" data-t="${esc(t)}"${counts(t) ? '' : ' disabled'}>${t === 'all' ? 'All types' : esc(t)}<em>${counts(t)}</em></button>`).join('');
      const head = COLS.map(c => `<button class="th ${c[2]}${s.sort.k === c[0] ? ' sorted' : ''}" data-act="sort" data-k="${c[0]}" aria-sort="${s.sort.k === c[0] ? (d < 0 ? 'descending' : 'ascending') : 'none'}">${c[1]}${s.sort.k === c[0] ? `<i class="arr${d < 0 ? ' dn' : ''}"></i>` : ''}</button>`).join('');
      let body = '';
      if (!rows.length) body = '<div class="empty">No item matches these filters.</div>';
      else if (s.group) {
        const groups = groupTypes(rows);
        const gv = g => s.sort.k === 'type' ? g.type : ['n', 'ah', 'vendor', 'de', 'total'].includes(s.sort.k) ? g.items.reduce((a, i) => a + Math.max(0, val(i)), 0) : g.total;
        groups.sort((a, b) => { const x = gv(a), y = gv(b); return (typeof x === 'string' ? x.localeCompare(y) : x - y) * d || b.total - a.total; });
        body = groups.map(g => {
          const k = 't:' + g.type, open = !s.collapsed.has(k);
          return `<button class="tgrp" data-act="fold" data-key="${k}" aria-expanded="${open}">${chev(open)}<span class="gl">${esc(g.type)} <em>&middot; ${g.units} ${g.units === 1 ? 'unit' : 'units'}, ${g.items.length} ${g.items.length === 1 ? 'item' : 'items'}</em></span><span class="r">${money(g.total)}</span></button>` + (open ? g.items.sort(cmp).map(rowB).join('') : '');
        }).join('');
      } else body = rows.slice().sort(cmp).map(rowB).join('');
      const sum = rows.reduce((a, i) => a + i.total, 0), units = rows.reduce((a, i) => a + i.n, 0);
      return `<div class="filters"><div class="frow"><span class="flab">Sell way</span>${wayChip('all', 'All', ITEMS.length)}${WAYS.map(w => wayChip(w, WAY[w].short, G[w].items.length)).join('')}
        <button class="chip tgl${s.group ? ' on' : ''}" data-act="group" aria-pressed="${s.group}">Group by type</button></div><div class="frow types"><span class="flab">Type</span>${typeChips}</div></div>
        <div class="tbl"><div class="tr th-row">${head}</div><div class="tbody" data-scroll>${body}</div></div>
        <div class="foot"><span>${rows.length} of ${ITEMS.length} items, ${units} units &middot; ${skipNote()}</span><span class="fsum">Total ${money(sum)}</span></div>`;
    },
    act(n, el, ctl) {
      const s = ctl.s;
      if (n === 'fold') return fold(ctl, el.dataset.key);
      if (n === 'way') { s.way = el.dataset.w; if (s.type !== 'all' && !ITEMS.some(i => (s.way === 'all' || i.best === s.way) && i.type === s.type)) s.type = 'all'; return true; }
      if (n === 'type') { s.type = el.dataset.t; return true; }
      if (n === 'group') { s.group = !s.group; return true; }
      if (n === 'sort') { const k = el.dataset.k; s.sort = s.sort.k === k ? { k, d: -s.sort.d } : { k, d: ['name', 'type', 'best'].includes(k) ? 1 : -1 }; return true; }
    },
  };

  // ---------- C: icon grid like the bag ----------
  const SKIP_NAMES = { soulbound: ['Hearthstone', 'Lionheart Helm', 'Argent Defender', 'Tabard of the Hand', 'Black Whelp Cloak', 'Cenarion Bracers', 'Ironforge Tabard', 'Shimmering Boots', 'Dark Iron Pulverizer', 'Ring of Valor', 'Warsong Insignia'],
    quest: ['Sealed Letter', 'Un\'Goro Soil', 'Gorishi Scale', 'Bloodscalp Tusk', 'Frostmaw\'s Mane', 'Tablet Shard', 'Crate of Supplies', 'Faded Journal', 'Oakenscowl Pelt', 'Scarlet Key', 'Dusty Parcel', 'Moss-Twined Heart', 'Rune of Return', 'Letter to Orgrimmar', 'Wolf Fang'] };
  const BAG = (() => { // a stable bag order: sellable stacks, skipped items and empty slots shuffled with a fixed seed
    const all = ITEMS.map(i => ({ k: 'item', i }));
    ['soulbound', 'quest'].forEach(t => { for (let n = 0; n < SKIPPED[t]; n++) all.push({ k: 'skip', t, name: SKIP_NAMES[t][n % SKIP_NAMES[t].length] }); });
    const size = Math.ceil((all.length + 8) / 16) * 16; while (all.length < size) all.push({ k: 'empty' });
    let seed = 20261203; const rnd = () => (seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296;
    for (let i = all.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [all[i], all[j]] = [all[j], all[i]]; }
    return all;
  })();
  const slot = (it, s) => {
    const on = (!s.way || it.best === s.way) && (!s.type || it.type === s.type);
    return `<button class="slot w-${it.best}${on ? '' : ' dim'}${s.sel === it.id ? ' sel' : ''}" data-act="pick" data-id="${it.id}" data-item="${it.id}" aria-label="${esc(it.name)}, ${it.n}, best way ${WAY[it.best].short}"><i class="ico" style="--h:${it.hue}"></i>${it.n > 1 ? `<b class="cnt">${it.n}</b>` : ''}<span class="wk">${WAY[it.best].key}</span></button>`;
  };
  const detail = s => {
    const it = s.sel == null ? null : ITEMS[s.sel];
    if (!it) return '<div class="det hint">Click a slot for its values. Hover shows the same in a tooltip.</div>';
    const rows = WAYS.map(w => `<div class="drow${w === it.best ? ' best' : ''}"><span>${WAY[w].label}</span>${it.val[w] == null ? '<span class="m z">n/a</span>' : money(it.val[w])}</div>`).join('');
    return `<div class="det"><div class="dn">${icon(it)}${nameHTML(it)}</div><div class="dsub">${esc(it.type)}</div>${rows}${it.runner ? `<div class="dgood">+${money(it.margin * it.n)} over ${WAY[it.runner].short.toLowerCase()}</div>` : ''}<button class="btn" data-act="noop">Open in the Ledger</button></div>`;
  };
  const C = {
    id: 'c-', title: 'C: icon grid like the bag', init: { way: null, type: null, sort: 'way', sel: 7 },
    render(ctl) {
      const s = ctl.s;
      const wayRow = w => `<button class="wrow w-${w}${s.way === w ? ' on' : ''}" data-act="way" data-w="${w}" aria-pressed="${s.way === w}"><i class="sw"></i><span class="wl">${WAY[w].label}</span><em>${G[w].units}</em>${money(G[w].total)}</button>`;
      const typeRow = t => `<button class="trw${s.type === t.type ? ' on' : ''}" data-act="type" data-t="${esc(t.type)}" aria-pressed="${s.type === t.type}"><span>${esc(t.type)}</span><em>${t.units}</em>${money(t.total)}</button>`;
      let grid = '';
      if (s.sort === 'way') grid = WAYS.filter(w => G[w].items.length).map(w => `<div class="glab w-${w}"><span>${WAY[w].label} <em>&middot; ${G[w].units}</em></span>${money(G[w].total)}</div>${G[w].items.map(i => slot(i, s)).join('')}`).join('');
      else if (s.sort === 'value') grid = ITEMS.slice().sort(byTotal).map(i => slot(i, s)).join('');
      else grid = BAG.map(e => e.k === 'item' ? slot(e.i, s) : e.k === 'empty' ? '<span class="slot empty"></span>' : `<span class="slot skip" data-skip="${e.t}" data-name="${esc(e.name)}"><i class="lock"></i></span>`).join('');
      const sortBtn = (k, l) => `<button class="chip${s.sort === k ? ' on' : ''}" data-act="sort" data-k="${k}">${l}</button>`;
      const filt = (s.way || s.type) ? `<button class="chip on clr" data-act="clear">${[s.way && WAY[s.way].short, s.type].filter(Boolean).map(esc).join(' + ')}<i class="x"></i></button>` : '';
      return `<div class="list-head ctl">${headLine()}<span class="sp"></span>${filt}<span class="flab">Order</span>${sortBtn('way', 'By way')}${sortBtn('value', 'By value')}${sortBtn('bag', 'Bag order')}</div>
        <div class="nstrip">${WAYS.map(wayRow).join('')}</div>
        <div class="cwrap"><div class="gridwrap" data-scroll><div class="grid">${grid}</div></div>
          <aside class="side2"><div class="slab">By sell way</div>${WAYS.map(wayRow).join('')}<div class="slab">By type</div><div class="tlist" data-scroll>${TYPES.map(typeRow).join('')}</div>${detail(s)}</aside></div>
        <div class="ndet">${detail(s)}</div>${foot(s.sort === 'bag' ? '<span class="dim">Dim slots are skipped; hover for why.</span>' : '')}`;
    },
    act(n, el, ctl) {
      const s = ctl.s;
      if (n === 'pick') { s.sel = s.sel === +el.dataset.id ? null : +el.dataset.id; return true; }
      if (n === 'way') { s.way = s.way === el.dataset.w ? null : el.dataset.w; return true; }
      if (n === 'type') { s.type = s.type === el.dataset.t ? null : el.dataset.t; return true; }
      if (n === 'sort') { s.sort = el.dataset.k; return true; }
      if (n === 'clear') { s.way = s.type = null; return true; }
      if (n === 'noop') return false;
    },
  };

  // ---------- D: summary first, then the list ----------
  const typeWays = t => { const o = { ah: 0, vendor: 0, de: 0 }; ITEMS.forEach(i => { if (i.type === t) o[i.best] += i.total; }); return o; };
  const D = {
    id: 'd-', title: 'D: summary first, then the list', init: { way: null, type: null, typesOpen: false },
    render(ctl) {
      const s = ctl.s, max = TYPES[0].total;
      const seg = (o, of) => WAYS.filter(w => o[w]).map(w => `<i class="sg w-${w}" style="width:${o[w] / of * 100}%"></i>`).join('');
      const wayRows = WAYS.map(w => `<button class="lg w-${w}${s.way === w ? ' on' : ''}" data-act="way" data-w="${w}" aria-pressed="${s.way === w}"><i class="sw"></i><span class="ln">${WAY[w].label}</span><em>${G[w].units}</em><span class="lv">${money(G[w].total)}</span><span class="lp">${share(G[w].total)}%</span></button>`).join('');
      const typeRows = TYPES.map(t => `<button class="tb${s.type === t.type ? ' on' : ''}" data-act="type" data-t="${esc(t.type)}" aria-pressed="${s.type === t.type}"><span class="tn">${esc(t.type)}</span><span class="track"><span class="fillbar" style="width:${t.total / max * 100}%">${seg(typeWays(t.type), t.total)}</span></span><span class="tv">${money(t.total)}</span></button>`).join('');
      const rows = ITEMS.filter(i => (!s.way || i.best === s.way) && (!s.type || i.type === s.type)).sort(byTotal);
      const sum = rows.reduce((a, i) => a + i.total, 0);
      const chips = (s.way ? `<button class="chip on clr" data-act="way" data-w="${s.way}">${WAY[s.way].label}<i class="x"></i></button>` : '') + (s.type ? `<button class="chip on clr" data-act="type" data-t="${esc(s.type)}">${esc(s.type)}<i class="x"></i></button>` : '');
      const list = rows.length ? rows.map(i => `<div class="lr" data-item="${i.id}">${icon(i)}<span class="iname">${nameHTML(i)}</span><span class="ltype">${esc(i.type)}</span><span class="lway">${pill(i.best)}</span><span class="iamt">${money(i.total)}</span></div>`).join('') : '<div class="empty">Nothing matches.</div>';
      return `<div class="dband"><div class="dways"><div class="list-head slim">${headLine()}</div>
          <div class="stack" role="img" aria-label="Value share by sell way">${seg(Object.fromEntries(WAYS.map(w => [w, G[w].total])), GRAND)}</div>${wayRows}</div>
        <div class="dtypes${s.typesOpen ? ' open' : ''}"><div class="slab">By type <em>click to filter</em></div><div class="tbox" data-scroll>${typeRows}</div></div></div>
        <div class="lhead"><span class="lt">${rows.length} ${rows.length === 1 ? 'item' : 'items'} <em>${money(sum)}</em></span>${chips}<span class="sp"></span><button class="chip tgl${s.typesOpen ? ' on' : ''}" data-act="types" aria-pressed="${!!s.typesOpen}">By type</button></div>
        <div class="lbody" data-scroll>${list}</div>${foot()}`;
    },
    act(n, el, ctl) {
      const s = ctl.s;
      if (n === 'way') { s.way = s.way === el.dataset.w ? null : el.dataset.w; return true; }
      if (n === 'type') { s.type = s.type === el.dataset.t ? null : el.dataset.t; return true; }
      if (n === 'types') { s.typesOpen = !s.typesOpen; return true; }
    },
  };

  return { today, A, B, C, D };
})();
