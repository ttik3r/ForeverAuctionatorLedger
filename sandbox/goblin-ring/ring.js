// Builds the window corner + medallion. scene(variant, on) returns the element; clicking the medallion toggles it.
const HEAD = 'goblinomics.png';

function medallion(on) {
  const b = document.createElement('button');
  b.className = 'med' + (on ? ' on' : '');
  b.type = 'button';
  b.setAttribute('aria-pressed', on ? 'true' : 'false');
  b.setAttribute('aria-label', 'Goblinomics');
  b.innerHTML = `
    <span class="glow"></span><span class="disc"></span><span class="sun"></span>
    <img class="head" src="${HEAD}" alt="">
    <span class="band art"></span><span class="band tint"></span><span class="band add"></span>
    <span class="band swap"></span><span class="rimlight"></span>`;
  return b;
}

function scene(variant, on, opts = {}) {
  const s = document.createElement('div');
  s.className = `scene v${variant}` + (opts.wide ? ' wide' : '');
  s.innerHTML = `
    <div class="frame">
      <div class="titlebar"></div>
      <div class="tabrow"><span class="tab">Ledger</span><span class="tab dim">Market</span><span class="tab dim">Activity</span></div>
      <div class="sub">Buys, restocks and crafts that fit your gold.</div>
    </div>
    ${opts.label ? '<span class="lbl"></span>' : ''}`;
  const med = medallion(on);
  s.appendChild(med);
  const swap = s.querySelector('.band.swap'), glow = s.querySelector('.glow');
  if (variant === 'a' || variant === 'd') swap.classList.add('gold');
  if (variant === 'c') { swap.classList.add('green'); glow.classList.add('green'); }
  const frame = s.querySelector('.frame'), lbl = s.querySelector('.lbl');
  const set = (v) => {
    med.classList.toggle('on', v);
    med.setAttribute('aria-pressed', v ? 'true' : 'false');
    frame.classList.toggle('on', v);
    if (lbl) lbl.textContent = v ? 'Goblinomics on' : 'off (Ledger)';
    s.dispatchEvent(new CustomEvent('mode', { detail: v }));
  };
  med.addEventListener('click', () => {
    const v = !med.classList.contains('on');
    med.classList.remove('pulse');
    if (v) { void med.offsetWidth; med.classList.add('pulse'); }
    set(v);
  });
  s.setMode = set;
  set(on);
  return s;
}
