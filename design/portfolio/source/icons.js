/* The icons. They come from the tray icon of the new interface (design/ui-refresh/spec.md, 5.5): right angles and whole pixels,
   worked out anew for every size, never scaled. The line is an eighth of the size, the handle three eighths.
   app: the line comes in at the top, turns, and ends in the handle. Paper on ink.
   setup: the same line lowers the handle into a tray. Ink on paper. */
const ICON_SIZES = [16, 20, 24, 28, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256];
function icon(kind, S) {                                                                     // a list of [colour, x, y, width, height]
  let l = Math.max(2, Math.floor(S / 8)), b = Math.floor(S * 3 / 8 + .5); if ((b - l) % 2) b++;
  if (kind === 'app') {
    const m = Math.round(S / 8), sx = S - m - b, hy = sx + (b - l) / 2;
    return [[INK, 0, 0, S, S], [PAPER, m, 0, l, hy + l], [PAPER, m, hy, sx - m, l], [PAPER, sx, sx, b, b]];
  }
  if ((S - l) % 2) l++; if ((S - b) % 2) b++;                                                // all of it stands about the middle
  const e = Math.max(1, Math.round(S / 16)), w = Math.max(2, Math.floor(S / 8)), y = Math.round(S * 5 / 16), top = Math.round(S * 9 / 16), low = S - e;
  return [[PAPER, 0, 0, S, S], [INK, e, top, w, low - top], [INK, S - e - w, top, w, low - top], [INK, e, low - w, S - 2 * e, w], [INK, (S - l) / 2, 0, l, y], [INK, (S - b) / 2, y, b, b]];
}
const iconSvg = (kind, S = 256) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${S} ${S}" width="${S}" height="${S}" shape-rendering="crispEdges">${icon(kind, S).map(([c, x, y, w, h]) => rect(x, y, w, h, c)).join('')}</svg>`;
/* the same as a picture with exactly S x S pixels */
function iconCanvas(kind, S) { const c = document.createElement('canvas'); c.width = c.height = S; const x = c.getContext('2d'); for (const [f, ...r] of icon(kind, S)) { x.fillStyle = f; x.fillRect(...r); } return c; }
/* A Windows .ico with all sizes: bitmaps up to 128, a PNG for 256. */
async function icoFile(kind, sizes = ICON_SIZES) {
  const parts = []; for (const S of sizes) {
    const c = iconCanvas(kind, S);
    if (S >= 256) { parts.push(new Uint8Array(await (await new Promise((r) => c.toBlob(r, 'image/png'))).arrayBuffer())); continue; }
    const d = c.getContext('2d').getImageData(0, 0, S, S).data, mask = Math.ceil(S / 32) * 4 * S, a = new Uint8Array(40 + S * S * 4 + mask), v = new DataView(a.buffer);
    v.setUint32(0, 40, true); v.setInt32(4, S, true); v.setInt32(8, 2 * S, true); v.setUint16(12, 1, true); v.setUint16(14, 32, true); v.setUint32(20, S * S * 4 + mask, true);
    for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) { const i = (y * S + x) * 4, o = 40 + ((S - 1 - y) * S + x) * 4; a[o] = d[i + 2]; a[o + 1] = d[i + 1]; a[o + 2] = d[i]; a[o + 3] = d[i + 3]; }
    parts.push(a);
  }
  const head = new Uint8Array(6 + 16 * parts.length), v = new DataView(head.buffer); v.setUint16(2, 1, true); v.setUint16(4, parts.length, true); let at = head.length;
  parts.forEach((p, i) => { const o = 6 + 16 * i, S = sizes[i]; head[o] = head[o + 1] = S & 255; v.setUint16(o + 4, 1, true); v.setUint16(o + 6, 32, true); v.setUint32(o + 8, p.length, true); v.setUint32(o + 12, at, true); at += p.length; });
  return new Blob([head, ...parts], { type: 'image/x-icon' });
}
/* the tray icon itself, state ok, from the specification: only to be shown beside the others */
function trayIcon(S, ink) { const l = Math.floor(S / 8), t = Math.floor(S / 16); let b = Math.floor(S * 3 / 8 + .5); if ((b - l) % 2) b++; const x = t + (b - l) / 2, sx = S - t - b, sy = S - b, hy = sy + (b - l) / 2; return [[ink, x, t, l, hy + l - t], [ink, x, hy, sx - x, l], [ink, sx, sy, b, b]]; }
