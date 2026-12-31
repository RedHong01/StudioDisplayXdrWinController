/* Direction A. Five words hang on one line; the row with the problem has slipped, so the line is broken there.
   Layers, from the back: paper, the whole line, the black behind the slipped row, the slipped row itself. */
function posterA(lang) {
  const PAPER = '#f8f7f5', INK = '#001122', ORANGE = '#f4a000';
  const t = WORDS[lang], a = t.a, zh = lang === 'zh';
  const M = 72, R = 1528, TH = 44, TOP = 40, ROW = 346, SLIP = 410;   // margins, line, first row, row height, slip
  const IN = zh ? [234.6, 258.9, 254.9, 256, 258.9] : [263.3, 249.8, 263.3, 256, 258.6];                 // so that the ink, not the em box, starts on one edge
  const text = (x, y, size, s, more = '') => `<text x="${x}" y="${y}" font-size="${size}" ${more}>${s}</text>`;
  const lines = (list, x, mid, size, lh, more = '') => list.map((s, k) => text(x, mid - (list.length - 1) * lh / 2 + k * lh + size * .34, size, s, more)).join('');
  const rect = (x, y, w, h, fill, cls = '') => `<rect ${cls ? `class="${cls}" ` : ''}x="${x}" y="${y}" width="${w}" height="${h}" fill="${fill}"/>`;
  const row = (i) => {
    const mid = TOP + (i + .5) * ROW, hdr = i === 3, latin = !zh || hdr, size = hdr ? 383 : latin ? 302 : 324;
    const base = mid + size * (latin ? .325 : .375);
    let g = rect(M, mid - TH / 2, 150, TH, INK, 'a-tick');
    g += `<text class="a-word" x="${IN[i]}" y="${base}" font-size="${size}" ${latin ? `letter-spacing="${-.012 * size}"` : 'font-weight="600"'}>${a.rows[i]}</text>`;
    if (!hdr) g += `<g class="a-note">${lines(a.notes[i], zh ? 1000 : 1144, mid, zh ? 32 : 35, zh ? 50 : 44)}</g>`;
    return g;
  };
  const y3 = TOP + 3 * ROW, by = TOP + 5 * ROW, sy = by + 150, hx = M + (R - M) * .62;    // the slipped row; where the line turns; the handle at 62 % of its track
  let s = rect(0, 0, 1600, 2400, PAPER) + rect(M, 0, TH, sy + TH, INK, 'a-line');
  for (const i of [0, 1, 2, 4]) s += `<g class="a-row" data-row="${i}">${row(i)}</g>`;
  s += `<g class="a-void">${rect(0, y3, SLIP + 2, ROW, INK, 'a-hole')}<g class="a-gap" fill="${PAPER}">${lines(a.notes[3], M, y3 + ROW / 2, zh ? 32 : 33, zh ? 50 : 44)}</g></g>`;
  s += `<g class="a-strip" transform="translate(${SLIP} 0)">${rect(0, y3, 1600 + SLIP, ROW, ORANGE, 'a-ground')}${rect(M, y3, TH, ROW, INK)}${row(3)}</g>`;
  s += rect(hx, sy + TH / 2 - 2, R - hx, 4, INK, 'a-thin') + rect(M, sy, hx - 88 - M, TH, INK, 'a-fill') + rect(hx - 88, sy - 50, 176, TH + 100, PAPER, 'a-air') + rect(hx - 66, sy + TH / 2 - 66, 132, 132, INK, 'a-knob');
  s += `<g class="a-ext">${text(267, sy - 40, zh ? 48 : 56, t.ext)}</g>`;
  s += `<text class="a-level" x="${R}" y="${sy - 40}" font-size="190" text-anchor="end" letter-spacing="-4"><tspan class="a-num">62</tspan><tspan font-size="95" dx="6">%</tspan></text>`;
  s += text(M - 4, 2180, 100, NAME, 'textLength="1462" lengthAdjust="spacing"') + rect(M, 2228, R - M, 3, INK);
  s += text(M, 2286, 27, REPO, 'class="mono"') + text(R, 2286, zh ? 30 : 32, t.free, 'text-anchor="end"') + text(M, 2338, zh ? 30 : 32, t.apart);
  return `<svg class="poster a" viewBox="0 0 1600 2400" xmlns="http://www.w3.org/2000/svg" lang="${zh ? 'zh-CN' : 'en'}">${s}</svg>`;
}
