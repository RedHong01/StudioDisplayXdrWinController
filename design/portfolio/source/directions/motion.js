/* The three posters in motion. Every loop starts and ends with the printed poster, and a frame depends only on the time t (ms). */
const MOTION = (() => {
  const clamp = (v) => (v < 0 ? 0 : v > 1 ? 1 : v), part = (t, from, length) => clamp((t - from) / length);
  const out = (u) => (u >= 1 ? 1 : 1 - 2 ** (-10 * u));                                   // fast, then settles
  const mix = (a, b, u) => a.map((v, i) => Math.round(v + (b[i] - v) * u));
  return {
    /* The row is out; it slides home and loses its colour; three presses up, three down; it slips again. */
    a: {
      length: 11000,
      ready: (root) => Object.fromEntries(['strip', 'ground', 'void', 'hole', 'fill', 'air', 'knob', 'thin', 'num'].map((k) => [k, root.querySelector('.a-' + k)])),
      frame(r, t) {
        const M = 72, R = 1528, slip = t < 3400 ? 1 : t < 8950 ? 1 - out(part(t, 3400, 900)) : out(part(t, 8950, 900));
        const colour = t < 4000 ? 1 : t < 8700 ? 1 - part(t, 4000, 260) : part(t, 8700, 140), home = slip < .0005;
        r.strip.setAttribute('transform', `translate(${(410 * slip).toFixed(2)} 0)`);
        r.hole.setAttribute('width', 410 * slip + 2);
        r.ground.setAttribute('fill', `rgb(${mix([248, 247, 245], [244, 160, 0], colour)})`); r.ground.style.opacity = home && !colour ? 0 : 1; r.void.style.opacity = home ? 0 : 1;
        let level = 62, shown = 62; for (const [at, by] of [[5200, 5], [5600, 5], [6000, 5], [7000, -5], [7400, -5], [7800, -5]]) { level += by * out(part(t, at, 260)); if (t >= at) shown += by; }
        const hx = M + (R - M) * level / 100;
        r.fill.setAttribute('width', hx - 88 - M); r.air.setAttribute('x', hx - 88); r.knob.setAttribute('x', hx - 66); r.thin.setAttribute('x', hx); r.thin.setAttribute('width', R - hx);
        if (r.num.textContent !== String(shown)) r.num.textContent = shown;
      },
    },
    /* The ladder; dark; twenty presses, five percent each; then every band keeps its own level. The laptop's screen never changes. */
    b: {
      length: 13500,
      ready: (root) => ({ field: root.querySelector('.b-field'), name: root.querySelector('.b-name'), texts: [...root.querySelectorAll('.b-tags text')], last: '' }),
      frame(r, t) {
        let levels = (n) => n, tags = () => true, key = 'ladder';
        if (t >= 3600 && t < 4300) { const u = part(t, 3600, 600); levels = (n) => Math.round(n * (1 - u)); tags = () => false; key = 'fall' + Math.round(u * 20); }
        else if (t >= 4300 && t < 9900) { const k = Math.min(20, Math.max(0, Math.floor((t - 4800) / 210) + 1)); levels = () => k; tags = (n) => n === k; key = 'press' + k; }
        else if (t >= 9900 && t < 11600) { const set = Math.floor((t - 9900) / 80); if (set < 20) { levels = (n) => (n <= set ? n : 20); tags = (n) => n <= set; key = 'set' + set; } }
        if (key === r.last) return; r.last = key;
        paintB(r.field, levels, tags);
        r.name.setAttribute('fill', levels(20) <= 10 ? '#f8f7f5' : '#001122');
        for (const e of r.texts) { const n = +e.dataset.band; e.style.display = tags(n) ? '' : 'none'; e.setAttribute('fill', levels(n) <= 10 ? '#f8f7f5' : '#001122'); }
      },
    },
    /* The poster goes black for a while, and comes back step by step. */
    c: {
      length: 10800,
      ready: (root) => ({ words: [...root.querySelectorAll('.c-word')].sort((a, b) => a.dataset.step - b.dataset.step), dot: root.querySelector('.c-dot'), text: root.querySelector('.c-text') }),
      frame(r, t) {
        const on = (from, length = 140) => (t < 3800 ? 1 : part(t, from, length)), each = 2000 / r.words.length;
        r.words.forEach((w, i) => { w.style.opacity = on(5200 + i * each); }); r.dot.style.opacity = on(7250, 60); r.text.style.opacity = on(7600, 300);
      },
    },
  };
})();
