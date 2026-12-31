/* The poster in motion, and every advertisement with it. The loop starts and ends with the printed picture, and a frame depends only on the time t (ms):
   the row is out; it slides home and loses its colour; three presses up, three down; it slips again. */
const LOOP = 11000;
function motion(root) {
  const g = JSON.parse(root.dataset.geo), e = Object.fromEntries(['strip', 'ground', 'piece', 'void', 'hole', 'fill', 'air', 'knob', 'thin', 'num'].map((k) => [k, root.querySelector('.a-' + k)])), y = +e.fill.getAttribute('x');
  const clamp = (v) => (v < 0 ? 0 : v > 1 ? 1 : v), part = (t, from, length) => clamp((t - from) / length), out = (u) => (u >= 1 ? 1 : 1 - 2 ** (-10 * u));            // fast, then settles
  const mix = (u) => [[248, 244], [247, 160], [245, 0]].map(([a, b]) => Math.round(a + (b - a) * u)), n = (v) => +v.toFixed(2);
  /* writes only what has changed: the row stands still for most of the loop, and then nothing is written at all */
  const seen = new Map(), set = (part, name, value) => { const key = part + ' ' + name, v = String(value); if (seen.get(key) !== v) { seen.set(key, v); e[part].setAttribute(name, v); } };
  return (time) => {
    const t = ((time % LOOP) + LOOP) % LOOP, slip = t < 3400 ? 1 : t < 8950 ? 1 - out(part(t, 3400, 900)) : out(part(t, 8950, 900));
    const colour = t < 4000 ? 1 : t < 8700 ? 1 - part(t, 4000, 260) : part(t, 8700, 140), home = slip < .0005;
    set('strip', 'transform', `translate(${n(g.S * slip)} 0)`); set('hole', 'width', n(g.S * slip + 2));
    set('ground', 'fill', `rgb(${mix(colour)})`); set('ground', 'opacity', home && !colour ? 0 : 1); set('void', 'opacity', home ? 0 : 1); set('piece', 'opacity', home && !colour ? 0 : 1);
    let level = g.level, shown = g.level; for (const [at, by] of [[5200, 5], [5600, 5], [6000, 5], [7000, -5], [7400, -5], [7800, -5]]) { level += by * out(part(t, at, 260)); if (t >= at) shown += by; }
    const hx = level === g.level ? Math.round(g.M + (g.R - g.M) * level / 100) : n(g.M + (g.R - g.M) * level / 100);
    set('fill', 'width', n(hx - g.air - y)); set('air', 'x', n(hx - g.air)); set('knob', 'x', n(hx - g.knob / 2)); set('thin', 'x', hx); set('thin', 'width', n(g.R - hx));
    if (e.num && e.num.textContent !== String(shown)) e.num.textContent = shown;
  };
}
