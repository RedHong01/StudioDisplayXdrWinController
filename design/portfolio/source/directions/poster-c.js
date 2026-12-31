/* Direction C. The screen goes black for a while, and the picture comes back: coarse and dark first, sharp and bright at the end.
   Every step has half the cell of the one before, 40, 20 and 10, and the last is no longer made of cells.
   fit: where on its grid a word is easiest to read, so that a stem fills a cell and does not straddle two. */
const C_STEPS = {
  zh: { font: '900 684px "Noto Serif SC"', box: [720, 760], base: 616, at: [[36, 60], [720, 60], [36, 786], [720, 786]], fit: [[8, 12], [6, 8], [4, 7]], cell: [40, 20, 10, 0], light: [.24, .45, .74, 1], pad: 10, dot: [1424, 1330, 104] },
  en: { font: '640px "P Garamond"', box: [1540, 680], base: 500, at: [[40, 30], [40, 540], [48, 1050]], fit: [[8, 20], [8, 0]], cell: [40, 20, 0], light: [.26, .52, 1], pad: 20, dot: [1424, 1446, 104] },
};
function posterC(lang) {
  const PAPER = '#f8f7f5', INK = '#001122', GREEN = '#1ed860', t = WORDS[lang], c = t.c, zh = lang === 'zh', M = 72, R = 1528, S = C_STEPS[lang];
  const text = (x, y, size, s, more = '') => `<text x="${x}" y="${y}" font-size="${size}" ${more}>${s}</text>`;
  const lines = (list, x, y, size, lh, more = '') => list.map((s, k) => text(x, y + k * lh, size, s, more)).join('');
  const last = S.at.length - 1, size = +S.font.match(/(\d+)px/)[1];
  let s = `<g class="c-word" data-step="${last}"><text x="${S.at[last][0] + S.pad}" y="${S.at[last][1] + S.base}" font-size="${size}" ${zh ? 'font-weight="900"' : `letter-spacing="${-.01 * size}"`}>${c.words[last]}</text></g>`;
  s += `<rect class="c-dot" x="${S.dot[0]}" y="${S.dot[1]}" width="${S.dot[2]}" height="${S.dot[2]}" fill="${GREEN}"/><g class="c-text">`;
  s += lines(c.story, M, 1744, zh ? 50 : 47, zh ? 76 : 68) + lines(c.more, zh ? 980 : 1014, 1728, 28, zh ? 42 : 36);
  s += text(M - 4, 2142, 100, NAME, 'textLength="1462" lengthAdjust="spacing"') + `<rect x="${M}" y="2186" width="${R - M}" height="3"/>`;
  s += text(M, 2250, 27, REPO, 'class="mono"') + text(R, 2250, zh ? 30 : 32, t.free, 'text-anchor="end"') + text(M, 2306, zh ? 30 : 32, t.apart) + '</g>';
  const cv = S.at.slice(0, -1).map((p, i) => {
    const k = S.cell[i], w = (Math.ceil(S.box[0] / k) + 1) * k, h = (Math.ceil(S.box[1] / k) + 1) * k;
    return `<canvas class="c-word" data-step="${i}" style="position:absolute;left:${(p[0] - S.fit[i][0]) / 16}%;top:${(p[1] - S.fit[i][1]) / 24}%;width:${w / 16}%;height:${h / 24}%"></canvas>`;
  }).join('');
  return `<div style="position:absolute;inset:0;background:${INK}"></div>${cv}<svg class="poster c" viewBox="0 0 1600 2400" xmlns="http://www.w3.org/2000/svg" lang="${zh ? 'zh-CN' : 'en'}" style="position:relative;fill:${PAPER}">${s}</svg>`;
}
function readyC(root, lang) {
  const S = C_STEPS[lang], c = WORDS[lang].c;
  for (const cv of root.querySelectorAll('canvas.c-word')) {
    const i = +cv.dataset.step, k = S.cell[i];
    lowRes(cv, (Math.ceil(S.box[0] / k) + 1) * k, (Math.ceil(S.box[1] / k) + 1) * k, k, S.light[i], (x) => { x.font = S.font; x.fillText(c.words[i], S.pad + S.fit[i][0], S.base + S.fit[i][1]); });
  }
}
