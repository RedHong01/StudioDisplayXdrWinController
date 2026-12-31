/* Direction B. The square on top is the external display: twenty bands, one press of the key each. The 5 is the reverse of its
   ground, so it is dark in the light, light in the dark, and gone in the middle. The small screen below is the laptop's: it has
   its own tone and never changes. */
const B = { cols: 200, rows: 200, band: 10, cell: 8, lapCols: 40, lapRows: 25, tag: 180 };
let B_FIVE = null;
const bFive = () => B_FIVE || (B_FIVE = cover(B.cols, B.rows, (x) => { x.font = '288px "P Garamond"'; x.fillText('5', 31, 187); }));
/* levels(band) gives the level of a band, 0 to 20; band 1 is at the bottom, band 20 at the top. tags(band): is its percentage shown? */
function paintB(canvas, levels, tags = () => true) {
  const five = bFive(), name = +canvas.dataset.name;                                             // how far the word for the external display reaches, in cells
  paintCells(canvas, B.cols, B.rows, (x, y) => {
    const n = 20 - Math.floor(y / B.band), k = levels(n), r = y % B.band;
    if (n === 20 && x >= 7 && x < name && r >= 1 && r < 9) return k <= 10;                             // that word, always readable
    if (x >= B.tag && x < B.tag + 11 && r >= 2 && r < 8 && tags(n)) return k <= 10;                          // the tag with the percentage
    return lit(x, y, k) === !!five[y * B.cols + x];
  });
}
function paintLaptop(canvas) { paintCells(canvas, B.lapCols, B.lapRows, (x, y) => !lit(x, y, 14)); }
function posterB(lang) {
  const PAPER = '#f8f7f5', INK = '#001122', t = WORDS[lang], b = t.b, zh = lang === 'zh', M = 72, R = 1528, F = B.rows * B.cell, bh = B.band * B.cell;
  const text = (x, y, size, s, more = '') => `<text x="${x}" y="${y}" font-size="${size}" ${more}>${s}</text>`;
  const lines = (list, x, y, size, lh) => { let at = y; return list.map((s) => { if (!s) { at += lh * .6; return ''; } const o = text(x, at, size, s); at += lh; return o; }).join(''); };
  let s = `<rect x="0" y="${F}" width="1600" height="${2400 - F}" fill="${PAPER}"/><g class="b-tags">`;
  for (let n = 1; n <= 20; n++) s += text(1520, F - (n - .5) * bh + 9, 27, n * 5 + '%', `class="mono" data-band="${n}" text-anchor="end" fill="${n <= 10 ? PAPER : INK}"`);
  s += `</g>` + text(M, zh ? 62 : 60, zh ? 46 : 52, t.ext, `class="b-name" fill="${INK}"`);
  const size = zh ? 30 : 32, lh = zh ? 46 : 41, y0 = F + 256;
  s += text(M - 4, F + 134, 100, NAME, 'textLength="1462" lengthAdjust="spacing"') + `<rect x="${M}" y="${F + 178}" width="${R - M}" height="3" fill="${INK}"/>`;
  s += text(M, y0 + 246, size, t.lap) + text(M + 320, y0 + 246, size, b.still, 'text-anchor="end"');
  s += lines(b.left, 440, y0, size, lh) + lines(b.right, zh ? 1062 : 1046, y0, size, lh);
  s += text(M, 2286, 27, REPO, 'class="mono"') + text(R, 2286, zh ? 30 : 32, t.free, 'text-anchor="end"') + text(M, 2338, zh ? 30 : 32, t.apart);
  return `<canvas class="b-field" data-name="${zh ? 23 : 33}" style="position:absolute;left:0;top:0;width:100%;height:auto"></canvas><svg class="poster b" viewBox="0 0 1600 2400" xmlns="http://www.w3.org/2000/svg" lang="${zh ? 'zh-CN' : 'en'}" style="position:relative">${s}</svg><canvas class="b-lap" style="position:absolute;left:${M / 16}%;top:${(F + 232) / 24}%;width:${B.lapCols * B.cell / 16}%;height:auto"></canvas>`;
}
function readyB(root) { paintB(root.querySelector('.b-field'), (n) => n); paintLaptop(root.querySelector('.b-lap')); }
