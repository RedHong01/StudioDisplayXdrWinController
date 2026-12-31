/* One dot in twenty is five percent. The twenty cells lie on a lattice (3x + 4y, modulo 20) and are lit in this order,
   so that every level is an even pattern of its own and one press adds exactly one cell in every twenty. */
const TWENTY = [0, 2, 11, 9, 14, 4, 19, 13, 5, 15, 10, 1, 3, 12, 7, 17, 6, 8, 16, 18];
const RANK = []; TWENTY.forEach((cell, i) => { RANK[cell] = i; });
const lit = (x, y, level) => RANK[(3 * x + 4 * y) % 20] < level;             // level 0 to 20
/* Which cells a drawing covers by more than half. */
function cover(cols, rows, draw, ss = 6) {
  const c = document.createElement('canvas'); c.width = cols * ss; c.height = rows * ss;
  const x = c.getContext('2d', { willReadFrequently: true }); x.scale(ss, ss); draw(x);
  const d = x.getImageData(0, 0, c.width, c.height).data, out = new Uint8Array(cols * rows);
  for (let r = 0; r < rows; r++) for (let q = 0; q < cols; q++) {
    let s = 0; for (let j = 0; j < ss; j++) for (let i = 0; i < ss; i++) s += d[((r * ss + j) * c.width + q * ss + i) * 4 + 3];
    out[r * cols + q] = s > 127.5 * ss * ss ? 1 : 0;
  }
  return out;
}
/* ink(x, y) says whether a cell is dark. */
function paintCells(canvas, cols, rows, ink, dark = [0, 17, 34], light = [248, 247, 245]) {
  if (canvas.width !== cols || canvas.height !== rows) { canvas.width = cols; canvas.height = rows; }
  const x = canvas.getContext('2d'), im = x.createImageData(cols, rows), d = im.data;
  for (let r = 0, i = 0; r < rows; r++) for (let q = 0; q < cols; q++, i += 4) { const c = ink(q, r) ? dark : light; d[i] = c[0]; d[i + 1] = c[1]; d[i + 2] = c[2]; d[i + 3] = 255; }
  x.putImageData(im, 0, 0);
}
/* A word as a low-resolution picture of it: every cell is the mean of what it covers. light is 0 to 1;
   a curve below 1 lifts the cells that are only partly covered, so that thin strokes stay visible. */
function lowRes(canvas, w, h, cell, light, draw, curve = .6, dark = [0, 17, 34], bright = [248, 247, 245]) {
  const cols = Math.ceil(w / cell), rows = Math.ceil(h / cell), ss = Math.max(4, Math.min(10, Math.round(cell / 2)));
  const c = document.createElement('canvas'); c.width = cols * ss; c.height = rows * ss;
  const x = c.getContext('2d', { willReadFrequently: true }); x.scale(ss / cell, ss / cell); draw(x);
  const d = x.getImageData(0, 0, c.width, c.height).data; canvas.width = cols; canvas.height = rows;
  const o = canvas.getContext('2d'), im = o.createImageData(cols, rows), p = im.data;
  for (let r = 0, i = 0; r < rows; r++) for (let q = 0; q < cols; q++, i += 4) {
    let s = 0; for (let j = 0; j < ss; j++) for (let k = 0; k < ss; k++) s += d[((r * ss + j) * c.width + q * ss + k) * 4 + 3];
    const a = Math.pow(s / 255 / ss / ss, curve) * light; for (let k = 0; k < 3; k++) p[i + k] = dark[k] + (bright[k] - dark[k]) * a; p[i + 3] = s ? 255 : 0;
  }
  o.putImageData(im, 0, 0);
}
