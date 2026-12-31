/* What the portfolio website does with a card that is not chosen: its own dot engine (src/dither-engine.js, mode floyd, published
   settings), written out for one picture that fills its card. Only for looking; the website keeps using its own. */
function siteDots(picture, target, cols) {
  const clamp = (v) => (v < 0 ? 0 : v > 1 ? 1 : v);
  const rows = Math.round(cols * 9 / 16), count = cols * rows;                             // the website has 176 to 384 columns, 240 on a card of 604 px
  const c = document.createElement('canvas'); c.width = cols; c.height = rows;
  const x = c.getContext('2d', { willReadFrequently: true }); x.imageSmoothingQuality = 'high'; x.drawImage(picture, 0, 0, cols, rows);
  const d = x.getImageData(0, 0, cols, rows).data, dark = new Float32Array(count);
  for (let i = 0; i < count; i++) dark[i] = 1 - (d[i * 4] * .2126 + d[i * 4 + 1] * .7152 + d[i * 4 + 2] * .0722) / 255;
  /* the curve of the picture: enough ink, and not too much */
  const N = 512, steps = new Float32Array(N), gain = .75, bias = -.01, contrast = 2.2;
  for (const v of dark) steps[Math.min(N - 1, Math.max(0, Math.floor(v * N)))]++;
  const bent = (s, b) => (b === 1 || s <= 0 || s >= 1 ? s : s ** b), inkOf = (v, t) => clamp(bent(clamp((v - t.from) / (t.to - t.from)), t.bend) * gain + bias);
  const level = (share) => { let seen = 0; for (let i = 0; i < N; i++) { seen += steps[i]; if (seen >= share * count) return (i + .5) / N; } return 1; };
  const inked = (t) => { let s = 0; for (let i = 0; i < N; i++) if (steps[i]) s += steps[i] * inkOf((i + .5) / N, t); return s / count; };
  const published = { from: .5 - .5 / contrast, to: .5 + .5 / contrast, bend: 1 }, now = inked(published); let tone = published;
  if (now < .15 || now > .57) {
    const light = now < .15, enough = (t) => (light ? inked(t) >= .15 : inked(t) <= .57), mix = (a, b, s) => a + (b - a) * s;
    const least = (at) => { let lo = 0, hi = 1; for (let i = 0; i < 10; i++) { const m = (lo + hi) / 2; if (enough(at(m))) hi = m; else lo = m; } return at(hi); };
    const ends = light ? { from: Math.min(published.from, level(.02) + .02), to: Math.min(published.to, Math.max(level(.985), level(.02) + .12)) } : { from: Math.max(published.from, level(.05)), to: Math.max(published.to, level(.97)) };
    if (ends.to - ends.from < .1) { if (light) ends.to = ends.from + .1; else ends.from = ends.to - .1; }
    const moved = (s) => ({ from: mix(published.from, ends.from, s), to: mix(published.to, ends.to, s), bend: 1 });
    tone = enough(moved(1)) ? least(moved) : least((s) => ({ ...moved(1), bend: mix(1, light ? .5 : 2.4, s) }));
  }
  const mean = (src, r) => { const run = (a) => { const o = new Float32Array(count), p = new Float32Array(count);
    for (let y = 0; y < rows; y++) for (let q = 0; q < cols; q++) { let s = 0, n = 0; for (let k = Math.max(0, q - r); k <= Math.min(cols - 1, q + r); k++) { s += a[y * cols + k]; n++; } o[y * cols + q] = s / n; }
    for (let q = 0; q < cols; q++) for (let y = 0; y < rows; y++) { let s = 0, n = 0; for (let k = Math.max(0, y - r); k <= Math.min(rows - 1, y + r); k++) { s += o[k * cols + q]; n++; } p[y * cols + q] = s / n; } return p; }; return run(run(src)); };
  const round = mean(dark, 7), near = mean(dark, 2), ink = new Float32Array(count), out = new Uint8Array(count);
  for (let i = 0; i < count; i++) ink[i] = inkOf(clamp(dark[i] + (dark[i] - round[i]) * .7 * Math.min(1, Math.abs(dark[i] - near[i]) / .05)), tone);
  for (let y = 0; y < rows; y++) for (let q = 0; q < cols; q++) { const i = y * cols + q, v = clamp(ink[i]), dot = v >= .535 ? 1 : 0, e = v - dot; out[i] = dot;
    if (q < cols - 1) ink[i + 1] += e * 7 / 16; if (y < rows - 1) { if (q) ink[i + cols - 1] += e * 3 / 16; ink[i + cols] += e * 5 / 16; if (q < cols - 1) ink[i + cols + 1] += e / 16; } }
  paintCells(target, cols, rows, (q, y) => out[y * cols + q], [69, 69, 69], [248, 247, 245]);
  return { cols, rows };
}
