/* The poster 「断了一行」 taken apart, so that everything else can be made of the same pieces:
   one line that hangs from the top, words on it, one row that has slipped (the line is broken there), and the turn at the
   bottom, where the line becomes the slider of the external display with its square handle.
   Colour appears only on the row with the problem. All measures are those of the poster (1600 wide), times f. */
const PAPER = '#f8f7f5', INK = '#001122', ORANGE = '#f4a000';
const LIGHT = { ground: PAPER, ink: INK, gap: INK, onGap: PAPER }, DARK = { ground: INK, ink: PAPER, gap: '#000000', onGap: PAPER };
const rect = (x, y, w, h, fill, cls = '') => `<rect${cls ? ` class="${cls}"` : ''} x="${x}" y="${y}" width="${w}" height="${h}" fill="${fill}"/>`;
const type = (x, y, size, s, more = '') => `<text x="${x}" y="${y}" font-size="${size}"${more ? ' ' + more : ''}>${s}</text>`;
/* lines of text whose middle is at mid */
const block = (list, x, mid, size, step, more = '') => list.map((s, k) => type(x, +(mid - (list.length - 1) * step / 2 + k * step + size * .34).toFixed(2), size, s, more)).join('');
const svg = (w, h, lang, body, more = '') => `<svg class="poster" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" xmlns="http://www.w3.org/2000/svg" lang="${lang === 'zh' ? 'zh-CN' : 'en'}"${more}>${body}</svg>`;

/* The name in one line, from x to x + width. */
const nameSize = (width) => width / (NAME_EM - .06);
const nameAt = (x, y, width, fill = INK) => { const s = nameSize(width); return type(+(x - .04 * s).toFixed(2), y, +s.toFixed(3), NAME, `class="name" fill="${fill}" textLength="${+(NAME_EM * s).toFixed(2)}" lengthAdjust="spacing"`); };

/* Where each word starts, from the left edge of the line, so that the ink and not the em box stands on one edge. */
const INSET = { zh: { pc: 162.6, cable: 186.9, picture: 182.9, hdr: 184, keys: 186.9 }, en: { pc: 191.3, cable: 177.8, picture: 191.3, hdr: 184, keys: 186.6 } };

/* o: lang, theme, W (width), f (size of the pieces), M and R (left and right margin), top and row (first row, row height),
   rows (which words), slip, notes { row: lines }, noteX, note and step (size and leading), gap and gapStep (the same in the black),
   hdr (size of HDR), sy (top of the slider's line), level, number (size of the figure, 0 for none), ext (size of its name, 0 for none), fade (size of the line's end) */
function hang(o) {
  const f = o.f, th = o.theme || LIGHT, zh = o.lang === 'zh', W = o.W, M = o.M, R = o.R, t = WORDS[o.lang], n = o.notes || {};
  const r = Math.round, TH = 2 * r(22 * f), tick = r(150 * f), at = o.rows.indexOf('hdr'), H = o.row, S = o.slip, bottom = o.top + o.rows.length * H;
  const word = (key, i) => {
    const hdr = key === 'hdr', ink = hdr ? INK : th.ink, latin = !zh || hdr, size = hdr ? o.hdr || 383 * f : (latin ? 302 : 324) * f, mid = o.top + (i + .5) * H;
    let g = rect(M + TH / 2, mid - TH / 2, tick - TH / 2, TH, ink, 'a-tick');          // starts inside the line, so that no edge is painted twice
    g += type(+(M + INSET[o.lang][key] * f).toFixed(2), +(mid + size * (latin ? .325 : .375)).toFixed(2), +size.toFixed(2), t.rows[key], `class="a-word" fill="${ink}" ${latin ? `letter-spacing="${+(-.012 * size).toFixed(3)}"` : 'font-weight="600"'}`);
    if (!hdr && n[key]) g += `<g class="a-note" fill="${th.ink}">${block(n[key], o.noteX, mid, o.note, o.step)}</g>`;
    return g;
  };
  const sy = o.sy, y = o.top + at * H, level = o.level ?? 62, air = r(88 * f), knob = 2 * r(66 * f), hair = Math.max(2, r(4 * f)), hx = r(M + (R - M) * level / 100);
  let s = rect(M, 0, TH, sy + TH, th.ink, 'a-line');
  o.rows.forEach((key, i) => { if (i !== at) s += `<g class="a-row">${word(key, i)}</g>`; });
  s += `<g class="a-void">${rect(0, y, S + 2, H, th.gap, 'a-hole')}<g class="a-gap" fill="${th.onGap}">${n.hdr ? block(n.hdr, M, y + H / 2, o.gap, o.gapStep) : ''}</g></g>`;
  s += `<g class="a-strip" transform="translate(${S} 0)">${rect(0, y, W + S, H, ORANGE, 'a-ground')}${rect(M, y, TH, H, INK, 'a-piece')}${word('hdr', at)}</g>`;
  s += rect(hx, sy + TH / 2 - hair / 2, R - hx, hair, th.ink, 'a-thin') + rect(M + TH / 2, sy, hx - air - M - TH / 2, TH, th.ink, 'a-fill') + rect(hx - air, sy - r(50 * f), 2 * air, TH + 2 * r(50 * f), th.ground, 'a-air') + rect(hx - knob / 2, sy + TH / 2 - knob / 2, knob, knob, th.ink, 'a-knob');
  if (o.ext) s += `<g class="a-ext" fill="${th.ink}">${type(+(M + 195 * f).toFixed(1), sy - r(40 * f), o.ext, t.ext)}</g>`;
  if (o.number) s += `<text class="a-level" x="${R}" y="${sy - r(40 * f)}" font-size="${o.number}" text-anchor="end" letter-spacing="${+(-o.number / 47.5).toFixed(2)}" fill="${th.ink}"><tspan class="a-num">${level}</tspan><tspan font-size="${o.number / 2}" dx="${+(o.number / 31.7).toFixed(1)}">%</tspan></text>`;
  /* what the moving version needs to know */
  return { body: s, geo: { M, R, S, W, air, knob, level, bottom, dark: th === DARK } };
}
const geo = (g) => ` data-geo='${JSON.stringify(g)}'`;

/* The poster itself, 1600 x 2400. */
function poster(lang) {
  const zh = lang === 'zh', t = WORDS[lang], M = 72, R = 1528;
  const h = hang({ lang, W: 1600, f: 1, M, R, top: 40, row: 346, rows: ['pc', 'cable', 'picture', 'hdr', 'keys'], slip: 410, notes: t.poster, noteX: zh ? 1000 : 1144,
    note: zh ? 32 : 35, step: zh ? 50 : 44, gap: zh ? 32 : 33, gapStep: zh ? 50 : 44, sy: 1920, number: 190, ext: zh ? 48 : 56 });
  let s = rect(0, 0, 1600, 2400, PAPER) + h.body;
  s += nameAt(M, 2180, R - M) + rect(M, 2228, R - M, 3, INK);
  s += type(M, 2286, 27, REPO, 'class="mono"') + type(R, 2286, zh ? 30 : 32, t.free, 'text-anchor="end"') + type(M, 2338, zh ? 30 : 32, t.apart);
  return svg(1600, 2400, lang, s, geo(h.geo));
}
