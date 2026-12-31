/* Makes an MP4 of a drawing that moves: every frame is drawn on its own, at its own time, so nothing is ever dropped.
   H.264, square pixels, fixed frame rate, no sound, no edit list, the index at the front: what Instagram asks for. */
const loadText = (url) => new Promise((ok, no) => { const r = new XMLHttpRequest(); r.open('GET', url); r.onload = () => ok(r.responseText); r.onerror = no; r.send(); });
async function film(el, W, H, { fps = 30, from = 0, length = LOOP, bitrate = 16e6 } = {}) {
  const css = (await loadText('fonts.css') + await loadText('poster.css')).replace(/\/\*[^]*?\*\//g, ''), frame = motion(el), count = Math.round(length * fps / 1000);
  const c = document.createElement('canvas'); c.width = W; c.height = H; const x = c.getContext('2d', { willReadFrequently: true }), img = new Image();      // not opaque: on an opaque canvas type gets the coloured edges of ClearType
  const blocks = Math.ceil(W / 16) * Math.ceil(H / 16);
  const chunks = []; let config, error; const enc = new VideoEncoder({ output: (k, meta) => { if (meta?.decoderConfig) config = meta.decoderConfig; const d = new Uint8Array(k.byteLength); k.copyTo(d); chunks.push({ d, key: k.type === 'key', t: k.timestamp }); }, error: (e) => { error = e; } });
  enc.configure({ codec: 'avc1.6400' + (blocks > 8704 ? '33' : blocks > 8192 ? '2a' : '28'), width: W, height: H, framerate: fps, bitrateMode: 'variable', bitrate, hardwareAcceleration: 'prefer-software', latencyMode: 'quality', avc: { format: 'avc' } });
  let last = '', yuv;
  for (let i = 0; i < count && !error; i++) {
    frame(from + i * 1000 / fps); const s = new XMLSerializer().serializeToString(el);
    if (s !== last) { last = s; const url = URL.createObjectURL(new Blob([s.replace('>', `><style>${css}</style>`)], { type: 'image/svg+xml' })); img.src = url; await img.decode(); URL.revokeObjectURL(url); x.drawImage(img, 0, 0, W, H); yuv = to420(x.getImageData(0, 0, W, H).data, W, H); }
    const f = new VideoFrame(yuv, { format: 'I420', codedWidth: W, codedHeight: H, timestamp: Math.round(i * 1e6 / fps), duration: Math.round(1e6 / fps), colorSpace: { primaries: 'bt709', transfer: 'bt709', matrix: 'bt709', fullRange: false } });
    if (!error) enc.encode(f, { keyFrame: i % (fps * 2) === 0 }); f.close(); while (!error && enc.encodeQueueSize > 4) await new Promise((r) => setTimeout(r, 2));
  }
  if (!error) await enc.flush(); if (error) throw error; if (chunks.length !== count) throw new Error(`${chunks.length} of ${count} frames`);
  return mp4(chunks, new Uint8Array(config.description), W, H, fps);
}
/* sRGB to Y'CbCr, BT.709, video range, 4:2:0 */
function to420(p, W, H) {
  const n = W * H, o = new Uint8Array(n * 3 / 2), w = W / 2; for (let i = 0; i < n; i++) { const r = p[4 * i], g = p[4 * i + 1], b = p[4 * i + 2]; o[i] = 16.5 + (.2126 * r + .7152 * g + .0722 * b) * 219 / 255; }
  for (let y = 0; y < H / 2; y++) for (let x = 0; x < w; x++) { let r = 0, g = 0, b = 0; for (const i of [2 * y * W + 2 * x, 2 * y * W + 2 * x + 1, (2 * y + 1) * W + 2 * x, (2 * y + 1) * W + 2 * x + 1]) { r += p[4 * i]; g += p[4 * i + 1]; b += p[4 * i + 2]; } r /= 4; g /= 4; b /= 4;
    const Y = .2126 * r + .7152 * g + .0722 * b, k = y * w + x; o[n + k] = 128.5 + (b - Y) / 1.8556 * 224 / 255; o[n + n / 4 + k] = 128.5 + (r - Y) / 1.5748 * 224 / 255; }
  return o;
}
function mp4(chunks, avcC, W, H, fps) {
  const cat = (l) => { const o = new Uint8Array(l.reduce((s, a) => s + a.length, 0)); let p = 0; for (const a of l) { o.set(a, p); p += a.length; } return o; }, str = (s) => Uint8Array.from(s, (ch) => ch.charCodeAt(0));
  const u32 = (...v) => cat(v.map((n) => Uint8Array.of(n >>> 24, n >>> 16 & 255, n >>> 8 & 255, n & 255))), u16 = (...v) => cat(v.map((n) => Uint8Array.of(n >>> 8 & 255, n & 255))), box = (t, ...p) => { const b = cat(p); return cat([u32(b.length + 8), str(t), b]); };
  const n = chunks.length, step = 1000, rate = fps * step, one = u32(0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000), length = Math.round(n * 1000 / fps);
  const ftyp = box('ftyp', str('isom'), u32(512), str('isomiso2avc1mp41'));
  const entry = box('avc1', new Uint8Array(6), u16(1), new Uint8Array(16), u16(W, H), u32(0x480000, 0x480000, 0), u16(1), new Uint8Array(32), u16(24, 65535), box('avcC', avcC), box('colr', str('nclx'), u16(1, 1, 1), Uint8Array.of(0)), box('pasp', u32(1, 1)));
  const moov = (at) => box('moov', box('mvhd', u32(0, 0, 0, 1000, length, 0x10000), u16(0x100, 0), u32(0, 0), one, u32(0, 0, 0, 0, 0, 0, 2)),
    box('trak', box('tkhd', u32(3, 0, 0, 1, 0, length, 0, 0), u16(0, 0, 0, 0), one, u32(W << 16, H << 16)),
      box('mdia', box('mdhd', u32(0, 0, 0, rate, n * step), u16(0x55c4, 0)), box('hdlr', u32(0, 0), str('vide'), u32(0, 0, 0), str('Video\0')),
        box('minf', box('vmhd', u32(1), u16(0, 0, 0, 0)), box('dinf', box('dref', u32(0, 1), box('url ', u32(1)))),
          box('stbl', box('stsd', u32(0, 1), entry), box('stts', u32(0, 1, n, step)), box('stss', u32(0, chunks.filter((c) => c.key).length, ...chunks.flatMap((c, i) => (c.key ? [i + 1] : [])))),
            box('stsc', u32(0, 1, 1, n, 1)), box('stsz', u32(0, 0, n, ...chunks.map((c) => c.d.length))), box('stco', u32(0, 1, at)))))));
  const head = ftyp.length + moov(0).length + 8, data = cat(chunks.map((c) => c.d));
  for (let i = 1; i < n; i++) if (chunks[i].t <= chunks[i - 1].t) throw new Error('frames out of order');
  return new Blob([ftyp, moov(head), u32(data.length + 8), str('mdat'), data], { type: 'video/mp4' });
}
