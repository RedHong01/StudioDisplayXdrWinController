/* Turns the Latin words of a drawing into outlines, so that an SVG file needs no font at all. The places of the letters
   (kerning, spacing) are the ones the browser has set; the shapes come from the open font files in fonts/. */
async function readFont(url) {
  const data = await new Promise((ok, no) => { const r = new XMLHttpRequest(); r.open('GET', url); r.responseType = 'arraybuffer'; r.onload = () => ok(r.response); r.onerror = () => no(new Error(url)); r.send(); });
  const v = new DataView(data), u8 = (p) => v.getUint8(p), u16 = (p) => v.getUint16(p), i16 = (p) => v.getInt16(p), u32 = (p) => v.getUint32(p), tag = (p) => String.fromCharCode(u8(p), u8(p + 1), u8(p + 2), u8(p + 3)), T = {};
  for (let i = 0; i < u16(4); i++) T[tag(12 + 16 * i)] = u32(20 + 16 * i);
  const em = u16(T.head + 18), long = u16(T.head + 50), start = (g) => T.glyf + (long ? u32(T.loca + 4 * g) : 2 * u16(T.loca + 2 * g));
  let map = 0; for (let i = 0; i < u16(T.cmap + 2); i++) { const s = T.cmap + u32(T.cmap + 8 + 8 * i); if (u16(s) === 12) { map = s; break; } if (u16(s) === 4) map = s; }
  const glyph = (code) => {
    if (u16(map) === 12) { for (let i = 0; i < u32(map + 12); i++) { const p = map + 16 + 12 * i; if (code >= u32(p) && code <= u32(p + 4)) return u32(p + 8) + code - u32(p); } return 0; }
    const n = u16(map + 6); for (let i = 0; i < n; i += 2) if (code <= u16(map + 14 + i)) { const from = u16(map + 16 + n + i), off = map + 16 + 3 * n + i; if (code < from) return 0; const add = u16(map + 16 + 2 * n + i), o = u16(off); if (!o) return (code + add) & 65535; const g = u16(off + o + 2 * (code - from)); return g && (g + add) & 65535; } return 0;
  };
  /* single substitutions of a feature, here lining figures */
  const swap = new Map(), G = T.GSUB;
  if (G) { const F = G + u16(G + 6), L = G + u16(G + 8); for (let i = 0; i < u16(F); i++) if (tag(F + 2 + 6 * i) === 'lnum') { const f = F + u16(F + 6 + 6 * i); for (let k = 0; k < u16(f + 2); k++) { const l = L + u16(L + 2 + 2 * u16(f + 4 + 2 * k)); for (let s = 0; s < u16(l + 4); s++) {
    let p = l + u16(l + 6 + 2 * s), kind = u16(l); if (kind === 7) { kind = u16(p + 2); p += u32(p + 4); } if (kind !== 1) continue; const c = p + u16(p + 2), list = [];
    if (u16(c) === 1) for (let q = 0; q < u16(c + 2); q++) list.push(u16(c + 4 + 2 * q)); else for (let q = 0; q < u16(c + 2); q++) for (let g = u16(c + 4 + 6 * q); g <= u16(c + 6 + 6 * q); g++) list.push(g);
    list.forEach((g, q) => { if (!swap.has(g)) swap.set(g, u16(p) === 1 ? (g + i16(p + 4)) & 65535 : u16(p + 6 + 2 * q)); }); } } } }
  /* the contours of a glyph: lists of [x, y, on the curve] */
  const contours = (g) => {
    let p = start(g); if (p === start(g + 1)) return []; const n = i16(p); p += 10;
    if (n < 0) { let out = [], flags; do { flags = u16(p); const child = u16(p + 2); p += 4; let dx, dy, a = 1, b = 0, c = 0, d = 1; if (flags & 1) { dx = i16(p); dy = i16(p + 2); p += 4; } else { dx = v.getInt8(p); dy = v.getInt8(p + 1); p += 2; }
      const f = () => { p += 2; return i16(p - 2) / 16384; }; if (flags & 8) a = d = f(); else if (flags & 64) { a = f(); d = f(); } else if (flags & 128) { a = f(); b = f(); c = f(); d = f(); }
      out = out.concat(contours(child).map((k) => k.map(([x, y, on]) => [a * x + c * y + dx, b * x + d * y + dy, on]))); } while (flags & 32); return out; }
    const ends = []; for (let i = 0; i < n; i++, p += 2) ends.push(u16(p)); p += 2 + u16(p); const count = ends[n - 1] + 1, fl = []; while (fl.length < count) { const f = u8(p++); fl.push(f); if (f & 8) for (let r = u8(p++); r; r--) fl.push(f); }
    const axis = (short, same) => { let s = 0; return fl.map((f) => { if (f & short) s += f & same ? u8(p++) : -u8(p++); else if (!(f & same)) { s += i16(p); p += 2; } return s; }); }, xs = axis(2, 16), ys = axis(4, 32), out = []; let from = 0;
    for (const e of ends) { const k = []; for (let i = from; i <= e; i++) k.push([xs[i], ys[i], fl[i] & 1]); out.push(k); from = e + 1; } return out;
  };
  return { path(ch, x, y, size, digits) {
    let g = glyph(ch.codePointAt(0)); if (swap.has(g)) g = swap.get(g); const k = size / em, P = ([a, b]) => `${+(x + a * k).toFixed(digits)} ${+(y - b * k).toFixed(digits)}`, half = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 1];
    return contours(g).map((c) => { const s = c.findIndex((q) => q[2]); if (s < 0) throw new Error('no point on the curve in ' + ch); const o = [...c.slice(s), ...c.slice(0, s), c[s]]; let d = 'M' + P(o[0]);
      for (let i = 1; i < o.length; i++) { if (o[i][2]) d += 'L' + P(o[i]); else { const to = o[i + 1][2] ? o[i + 1] : half(o[i], o[i + 1]); d += 'Q' + P(o[i]) + ' ' + P(to); if (o[i + 1][2]) i++; } } return d + 'Z'; }).join('');
  } };
}
const FONTS = {};
/* Every text of the drawing becomes one path. The drawing has to be in the page, with its fonts loaded. Returns the element. */
async function outline(el, digits = 2) {
  FONTS.serif ||= await readFont('fonts/EBGaramond-Regular.ttf'); FONTS.bold ||= await readFont('fonts/EBGaramond-SemiBold.ttf'); FONTS.mono ||= await readFont('fonts/CourierPrime-Regular.ttf');
  for (const t of el.querySelectorAll('text')) {
    const chars = []; const walk = (n) => { for (const c of n.childNodes) if (c.nodeType === 3) for (const ch of c.data) chars.push([ch, parseFloat(getComputedStyle(n).fontSize)]); else walk(c); }; walk(t);
    const font = getComputedStyle(t).fontFamily.includes('P Courier') ? FONTS.mono : +getComputedStyle(t).fontWeight >= 600 ? FONTS.bold : FONTS.serif;
    const d = chars.map(([ch, size], i) => { if (ch === ' ') return ''; if (ch > '\u024f') throw new Error('not in the font: ' + ch); const p = t.getStartPositionOfChar(i); return font.path(ch, p.x, p.y, size, digits); }).join('');
    const p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); p.setAttribute('fill', t.getAttribute('fill') || t.parentNode.getAttribute('fill') || INK); p.setAttribute('d', d); t.replaceWith(p);
  }
  return el;
}
