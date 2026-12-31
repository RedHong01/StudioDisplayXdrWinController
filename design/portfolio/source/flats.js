/* The flat pieces that come from the poster: advertisements, the website's card, GitHub's pictures, sharing. Built from kit.js. */

/* Advertisements for phones, 1440 wide. Three of the five words, larger notes, the address across the whole width.
   feed 4:5 for Instagram and Moments; tall 3:4 for Xiaohongshu; story 9:16; square 1:1, also the small cover of a WeChat article.
   name: the baseline of the name and its size in Chinese and in English; repo and small: the baselines of the address and of the small print. */
const ADS = {
  feed: { H: 1800, M: 72, top: 36, row: 330, f: .93, slip: 340, sy: 1166, number: 172, name: [1484, 200, 226], repo: 1606, small: [1672, 1720] },
  tall: { H: 1920, M: 72, top: 48, row: 356, f: .93, slip: 340, sy: 1258, number: 176, name: [1586, 206, 232], repo: 1714, small: [1784, 1834] },
  square: { H: 1440, M: 72, top: 14, row: 284, f: .86, slip: 360, sy: 980, number: 120, name: [1226, 158, 180], repo: 1332, small: [1386] },
  /* Instagram covers the top 14 % (358) and the bottom 35 % (from 1664) with its own controls: words only between them, the line above and below */
  story: { H: 2560, M: 90, top: 366, row: 308, f: .9, slip: 340, pull: 6, sy: 2150, number: 0, name: [1468, 146, 166], repo: 1562, small: [1610, 1650], beside: true },
};
function ad(lang, shape) {
  const zh = lang === 'zh', t = WORDS[lang], a = ADS[shape], W = 1440, M = a.M, R = W - M, f = a.f, sq = shape === 'square', notes = { noteX: (zh ? 905 : 1062) + (M - 72) - (sq ? 44 : 0) - (a.pull || 0), note: zh ? 50 : 47, step: zh ? 74 : 57 };
  const h = hang({ lang, W, f, M, R, top: a.top, row: a.row, rows: ['picture', 'hdr', 'keys'], slip: a.slip, notes: t.ad, ...notes, gap: zh ? 50 : 48, gapStep: zh ? 74 : 59, sy: a.sy, number: a.number, ext: a.number ? (zh ? 46 : 54) : 0 });
  const x = a.beside ? M + 170 : M, w = R - x, sm = w > 1200 ? 33 : 30.5, [y, big, latin] = a.name;
  let s = rect(0, 0, W, a.H, PAPER) + h.body + nameRow({ lang, x, y, size: zh ? big : latin, about: t.ad.about, ...notes, ...(zh ? (sq || a.beside ? { step: 66 } : {}) : a.beside ? { note: 42, step: 52 } : {}) });
  s += type(x, a.repo, +(w / 30).toFixed(2), REPO, 'class="mono"');
  a.small.forEach((y, i) => { s += type(x, y, sm, sq ? t.apart : t.ad.small[i]); });
  return svg(W, a.H, lang, s, geo(h.geo));
}
/* The large cover of a WeChat article, 2.35:1. WeChat writes the headline across the lower part, so there is only the line there. */
function article(lang) {
  const zh = lang === 'zh', W = 1800, H = 766, M = 84;
  const h = hang({ lang, W, f: 1.1, M, R: W - M, top: 120, row: 372, rows: ['hdr'], slip: 500, notes: { hdr: WORDS[lang].ad.wide }, gap: zh ? 62 : 54, gapStep: zh ? 92 : 66, sy: 610, number: 0, ext: 0 });
  return svg(W, H, lang, rect(0, 0, W, H, PAPER) + h.body, geo(h.geo));
}

/* Wide pictures: the slipped row, the slider, the name. The name stands under the thick part of the line; a few words beside it under
   the thin part. name: [baseline, size]; line: [size, step] of those words; gap: size of the words in the black. */
function wide({ lang = 'en', W, H, M, f, top, row, slip, sy, number = 0, name: [y, size], line, gap, theme = LIGHT }) {
  const t = WORDS[lang], R = W - M, thin = Math.round(M + (R - M) * .62) + Math.round(88 * f);
  const h = hang({ lang, theme, W, f, M, R, top, row, rows: ['hdr'], slip, notes: gap ? { hdr: t.ad.wide } : {}, gap, gapStep: gap && Math.round(gap * (lang === 'zh' ? 1.48 : 1.22)), sy, number, ext: 0 });
  let s = rect(0, 0, W, H, theme.ground) + h.body + (line ? nameRow({ lang, x: M, y, size, about: t.share, noteX: thin, note: line[0], step: line[1], fill: theme.ink }) : nameAt('en', M, y, size, theme.ink));
  return svg(W, H, lang, s, geo(h.geo));
}
/* The website's card. One picture for both languages, with the English name, as on every card there. The name is as wide as the thick part of
   the line with its handle, and nothing stands beside it: on a phone the website lifts this strip of the picture into the narrow bar. */
const COVER = { W: 1280, H: 720, M: 60, f: .76, top: 44, row: 244, slip: 345, sy: 364, name: [616, 217] };
const cover = () => wide(COVER);
const social = () => wide({ W: 1280, H: 640, M: 60, f: .72, top: 44, row: 236, slip: 351, sy: 358, name: [562, 140], line: [33, 42], gap: 38 });
const share = (lang) => wide({ lang, W: 1200, H: 630, M: 56, f: .7, top: 44, row: 232, slip: 310, sy: 356, name: lang === 'zh' ? [556, 122] : [554, 136], line: lang === 'zh' ? [31, 45] : [30.5, 39], gap: lang === 'zh' ? 37 : 33 });
const banner = (theme) => wide({ theme, W: 1280, H: 520, M: 40, f: .58, top: 36, row: 200, slip: 530, sy: 306, name: [462, 104], line: [33, 41], gap: 44 });
