/* The module info of each variant. Each returns { top, mid }: html slotted above or below the Net worth row. */
const LTV = (() => {
  const { MODS, ico, nm, esc, money } = LT;
  const go = '<i class="go"></i>';

  // A: one "From your tools" card, a line per module on, two columns, full width, between the summary line and the Net worth row.
  const a = mods => {
    if (!mods.length) return {};
    const rows = Math.ceil(mods.length / 2);
    return { top: `<div class="pn tools-a" data-tools><div class="ph">From your tools</div>
      <div class="pb" style="grid-template-rows:repeat(${rows},22px)">${mods.map(m => `<button class="tl-line" data-tab="${m.id}"${m.line.tip ? ` title="${esc(m.line.tip)}"` : ''}><span class="mname">${m.label}</span><span class="tx">${m.line.tx}</span><span class="rt">${m.line.rt}</span>${go}</button>`).join('')}</div></div>` };
  };

  // B: a compact card per module on, 4 across, wrapping to a second row. Header opens the tab.
  const WAYCOL = { ah: 'w-ah', vendor: 'w-vendor', de: 'w-de' };
  const card = m => {
    const c = m.card;
    const body = c.ways
      ? c.ways.map(w => `<div class="mr noico ${WAYCOL[w[0]]}"><span><span class="way">${w[1]}</span> <span class="dim">${w[2]}</span></span><span class="v">${money(w[3])}</span></div>`).join('')
      : c.rows.map(r => `<div class="mr">${ico(r[0])}<span class="iname">${nm(r[0], r[1])}</span><span class="v">${r[2]}</span></div>`).join('') + (c.more ? `<div class="more-row">${c.more}</div>` : '');
    return `<div class="pn mc"><div class="ph"><button class="mc-open" data-tab="${m.id}">${m.label}<span class="sp"></span><span class="sum">${c.sum}</span>${go}</button></div><div class="pb">${body}</div></div>`;
  };
  const b = mods => mods.length ? { top: `<div class="tools-b" data-tools>${mods.map(card).join('')}</div>` } : {};
  return { a, b };
})();
