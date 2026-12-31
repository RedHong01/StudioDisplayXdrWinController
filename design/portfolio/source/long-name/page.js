/* The pictures of the project page on the website, and the look of the installer. One picture serves both languages, so there are
   no words in them but 5K60 and HDR; the panels stand there in both. Sizes are those on a page 1440 wide: 12 columns are 1280.
   The displays are drawn here and are nobody's product. External and laptop are never mixed: one has a foot, the other a base. */

/* A picture file: beside this page, or put into it by bundle.pl. */
const link = (file) => (typeof EMBED === "undefined" ? file : EMBED[file] || file);
/* A piece of glass with its picture, cut at the edge. */
const glass = (x, y, w, h, b, inside, ground = PAPER) => rect(x - b, y - b, w + 2 * b, h + 2 * b, INK) + rect(x, y, w, h, ground) + (inside ? `<svg x="${x}" y="${y}" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${inside}</svg>` : '');
/* x, y: the outer corner; w: the outer width; b: the border. The glass is 16:9 outside, 16:10 on the laptop. */
const outside = (x, y, w, b, inside, ground) => { const gw = w - 2 * b, gh = Math.round(gw * 9 / 16), low = y + gh + 2 * b, mid = x + w / 2, neck = Math.round(w * .055) * 2, foot = Math.round(w * .19) * 2, tall = Math.round(w * .07); return { low: low + tall + b, art: glass(x + b, y + b, gw, gh, b, inside(gw, gh), ground) + rect(mid - neck / 2, low, neck, tall, INK) + rect(mid - foot / 2, low + tall, foot, b, INK) }; };
const laptop = (x, low, w, b, inside, ground) => { const out = Math.round(w * .09), gw = w - 2 * out - 2 * b, gh = Math.round(gw * 10 / 16), y = low - b - gh - 2 * b; return glass(x + out + b, y + b, gw, gh, b, inside(gw, gh), ground) + rect(x, low - b, w, b, INK); };

/* The panel, photographed in the prototype (panels/): state 'ok' or 'lost', Chinese and English beside each other.
   To be replaced by the finished program: the same file names, 372 units wide. Tops level, so that the rows can be compared; the space
   between two panels is that between two pictures on the page, so that four stand in one even row. */
const PANEL = { W: 372, gap: 24, H: { ok: 448, lost: 645 } };
const panels = (state) => { const W = 2 * PANEL.W + PANEL.gap, H = PANEL.H[state]; return svg(W, H, 'en', rect(0, 0, W, H, PAPER) + ['zh', 'en'].map((l, i) => `<image href="${link(`panels/${state}-${l}.png`)}" x="${i * (PANEL.W + PANEL.gap)}" y="0" width="${PANEL.W}"/>`).join('')); };

/* A repair in three pictures: one row has slipped, the screen is black, everything is back. */
function repair(step) {
  const W = 416, b = 7;
  const d = outside(0, 0, W, b, (w, h) => {
    if (step === 2) return '';
    const H = h / 2, size = 114, x = 30, at = (i) => H * (i + .5) + size * .325, S = 84, word = (s, i) => type(x - (i ? 0 : 3), +at(i).toFixed(1), size, s, `letter-spacing="${-.012 * size}"`);
    if (step === 3) return word('5K60', 0) + word('HDR', 1);
    return word('5K60', 0) + rect(0, H, w, H, INK) + `<g transform="translate(${S} 0)">${rect(0, H, w, H, ORANGE)}${word('HDR', 1)}</g>`;
  }, step === 2 ? INK : PAPER);
  return svg(W, d.low, 'en', rect(0, 0, W, d.low, PAPER) + d.art);
}

/* Four presses of a key. On the external display the level goes up by 5 % each time, just the width of the handle; the line runs across
   the whole glass. The laptop is off and keeps its level. rows: the space from line to line; k: the handle; size: that of the figures. */
function levels() {
  const W = 1280, b = 12, five = [0, 1, 2, 3, 4], figure = (x, y, size, n, fill) => `<text x="${x}" y="${y}" font-size="${size}" text-anchor="end" fill="${fill}">${n}<tspan font-size="${size / 2}" dx="${+(size / 26).toFixed(1)}">%</tspan></text>`;
  const big = outside(0, 0, 724, b, (w, h) => five.map((i) => {
    const k = Math.round(w / 40) * 2, l = 12, air = 9, level = 52 + 5 * i, y = Math.round(h / 2 + 10 + (i - 2) * 73), hx = Math.round(w * level / 100), end = w - 30;
    return rect(0, y - l / 2, hx - k / 2 - air, l, INK) + rect(hx - k / 2, y - k / 2, k, k, INK) + rect(hx + k / 2 + air, y - 1, end - hx - k / 2 - air, 2, INK) + figure(end, y - 10, 50, level, INK);
  }).join(''));
  const small = laptop(W - 500, big.low, 500, b, (w, h) => five.map((i) => {
    const k = Math.round(w / 40) * 2, level = 70, y = Math.round(h / 2 + 6 + (i - 2) * 45), hx = Math.round(w * level / 100), end = w - 18, dash = (from, to) => { let s = ''; for (let x = from; x < to; x += 10) s += rect(x, y - 1, Math.min(5, to - x), 2, PAPER); return s; };
    return `<g opacity=".64">${dash(0, hx - k / 2 - 5)}${rect(hx - k / 2, y - k / 2, k, k, PAPER)}${rect(hx - k / 2 + 2, y - k / 2 + 2, k - 4, k - 4, INK)}${dash(hx + k / 2 + 5, end)}${figure(end, y - 6, 30, level, PAPER)}</g>`;
  }).join(''), INK);
  return svg(W, big.low, 'en', rect(0, 0, W, big.low, PAPER) + big.art + small);
}

/* A screenshot in HDR: the piece that is drawn out of the display has the colours it has there. */
function shot() {
  const W = 1280, b = 12, wide = 820, sun = (w, h) => {
    const x = 372, y = Math.round(h * .6), r = 176, bars = [[352, 18], [276, 15], [196, 12], [120, 9], [54, 6]]; let at = y + 18, s = `<path d="M${x - r} ${y}a${r} ${r} 0 0 1 ${2 * r} 0z" fill="${ORANGE}"/>` + rect(0, y, w, 3, PAPER);
    for (const [bw, bh] of bars) { s += rect(x - bw / 2, at, bw, bh, ORANGE); at += bh + 12; } return s;
  };
  const cut = { x: 316, y: 62, w: 320, h: 276 }, d = outside(0, 0, wide, b, sun, INK), gw = wide - 2 * b, gh = Math.round(gw * 9 / 16), X = W - cut.w, Y = b + cut.y, x = b + cut.x, k = 10;
  const dash = (x0, x1, y, c) => { let s = ''; for (let p = x0; p < x1; p += 12) s += rect(p, y - 1, Math.min(6, x1 - p), 2, c); return s; }, down = (px, y0, y1, c) => { let s = ''; for (let p = y0; p < y1; p += 12) s += rect(px - 1, p, 2, Math.min(6, y1 - p), c); return s; };
  let s = rect(0, 0, W, d.low, PAPER) + d.art;
  s += dash(x, x + cut.w, Y, PAPER) + dash(x, x + cut.w, Y + cut.h, PAPER) + down(x, Y, Y + cut.h, PAPER) + down(x + cut.w, Y, Y + cut.h, PAPER);
  for (const px of [x, x + cut.w]) for (const py of [Y, Y + cut.h]) s += rect(px - k / 2, py - k / 2, k, k, PAPER);
  s += rect(wide + 14, Y, X - wide - 28, 2, INK) + rect(wide + 14, Y + cut.h - 2, X - wide - 28, 2, INK);                      // drawn out of the display, sideways
  s += rect(X, Y, cut.w, cut.h, INK) + `<svg x="${X}" y="${Y}" width="${cut.w}" height="${cut.h}" viewBox="${cut.x} ${cut.y} ${cut.w} ${cut.h}">${sun(gw, gh)}</svg>`;
  return svg(W, d.low, 'en', s);
}

/* The installer, only its look for now: the line lowers the handle into the tray. side: the tall picture at the left of the window, 164 x 314;
   corner: the small one at the top right of the pages after it, 55 x 55. Both are drawn at five times that. */
function wizard(kind) {
  if (kind === 'corner') return svg(55, 55, 'en', icon('setup', 55).map(([c, x, y, w, h]) => rect(x, y, w, h, c)).join(''));
  const W = 164, H = 314, l = 10, k = 38, mid = 82, tray = { y: 254, h: 36, w: 104 }, end = 226;
  let s = rect(0, 0, W, H, PAPER) + rect(mid - l / 2, 0, l, end, INK);
  for (let i = 0; i < 5; i++) s += rect(mid + l / 2, 26 + i * 34, 26, l, INK);
  s += rect(mid - k / 2, end, k, k, INK) + rect(mid - tray.w / 2, tray.y, l, tray.h, INK) + rect(mid + tray.w / 2 - l, tray.y, l, tray.h, INK) + rect(mid - tray.w / 2, tray.y + tray.h - l, tray.w, l, INK);
  return svg(W, H, 'en', s);
}
