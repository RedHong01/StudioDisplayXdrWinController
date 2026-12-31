/* The flat pieces that come from the poster: advertisements, the website's card, GitHub's pictures, sharing. Built from kit.js. */

/* Advertisements for phones, 1440 wide. Three of the five words, larger notes, the address across the whole width.
   feed 4:5 for Instagram and Moments; tall 3:4 for Xiaohongshu; story 9:16; square 1:1, also the small cover of a WeChat article.
   slip and hdr are chosen so that the tail of the R ends at the right margin, as on the poster. */
const ADS = {
  feed: { H: 1800, M: 72, top: 36, row: 330, f: .93, hdr: 348, slip: 340, sy: 1166, number: 172, name: 1396, rule: 1436, what: 1522, repo: 1594, small: [1670, 1718] },
  tall: { H: 1920, M: 72, top: 48, row: 346, f: .93, hdr: 348, slip: 340, sy: 1226, number: 176, name: 1480, rule: 1522, what: 1612, repo: 1688, small: [1772, 1822] },
  square: { H: 1440, M: 72, top: 14, row: 290, f: .86, hdr: 345, slip: 360, sy: 1008, number: 124, name: 1222, rule: 1258, what: 1330, small: [1386] },
  /* Instagram covers the top 14 % (358) and the bottom 35 % (from 1664) with its own controls: words only between them, the line above and below */
  story: { H: 2560, M: 90, top: 366, row: 308, f: .9, hdr: 335, slip: 340, pull: 6, sy: 2150, number: 0, name: 1390, what: 1475, repo: 1541, small: [1602, 1646], beside: true },
};
function ad(lang, shape) {
  const zh = lang === 'zh', t = WORDS[lang], a = ADS[shape], W = 1440, M = a.M, R = W - M, f = a.f, sq = shape === 'square';
  const h = hang({ lang, W, f, M, R, top: a.top, row: a.row, rows: ['picture', 'hdr', 'keys'], slip: a.slip, hdr: a.hdr, notes: t.ad, noteX: (zh ? 905 : 1062) + (M - 72) - (sq ? 44 : 0) - (a.pull || 0),
    note: zh ? 50 : 47, step: zh ? 74 : 57, gap: zh ? 50 : 48, gapStep: zh ? 74 : 59, sy: a.sy, number: a.number, ext: a.number ? (zh ? 46 : 54) : 0 });
  const x = a.beside ? M + 170 : M, w = R - x, sm = w > 1200 ? 33 : 30.5;
  let s = rect(0, 0, W, a.H, PAPER) + h.body + nameAt(x, a.name, w);
  if (a.rule) s += rect(x, a.rule, w, 3, INK);
  s += type(x, a.what, a.beside ? (zh ? 50 : 47) : 50, a.beside ? t.ad.whatShort : t.ad.what);
  if (a.repo) s += type(x, a.repo, +(w / 30).toFixed(2), REPO, 'class="mono"');
  a.small.forEach((y, i) => { s += type(x, y, sm, sq ? t.apart : t.ad.small[i]); });
  return svg(W, a.H, lang, s, geo(h.geo));
}
/* The large cover of a WeChat article, 2.35:1. WeChat writes the headline across the lower part, so there is only the line there. */
function article(lang) {
  const zh = lang === 'zh', W = 1800, H = 766, M = 84;
  const h = hang({ lang, W, f: 1.1, M, R: W - M, top: 120, row: 372, rows: ['hdr'], slip: 500, hdr: 412, notes: { hdr: WORDS[lang].ad.wide }, gap: 62, gapStep: zh ? 92 : 76, sy: 610, number: 0, ext: 0 });
  return svg(W, H, lang, rect(0, 0, W, H, PAPER) + h.body, geo(h.geo));
}

/* Wide pictures: the slipped row, the slider, the name. line: [baseline, size] of the sentence under the name; gap: size of the words in the black. */
function wide({ lang = 'en', W, H, M, f, top, row, slip, hdr, sy, number = 0, name, line, gap, theme = LIGHT }) {
  const t = WORDS[lang], R = W - M;
  const h = hang({ lang, theme, W, f, M, R, top, row, rows: ['hdr'], slip, hdr, notes: gap ? { hdr: t.ad.wide } : {}, gap, gapStep: gap && Math.round(gap * (lang === 'zh' ? 1.48 : 1.22)), sy, number, ext: 0 });
  let s = rect(0, 0, W, H, theme.ground) + h.body + nameAt(M, name, R - M, theme.ink);
  if (line) s += type(M, line[0], line[1], t.share, `fill="${theme.ink}"`);
  return svg(W, H, lang, s, geo(h.geo));
}
/* The website's card. One picture for both languages, so there is nothing to translate; the name stands on plain paper. */
const COVER = { W: 1280, H: 720, M: 60, f: .8, top: 60, row: 280, slip: 330, hdr: 303, sy: 484, number: 112, name: 658 };
const cover = () => wide(COVER);
const social = () => wide({ W: 1280, H: 640, M: 60, f: .72, top: 44, row: 236, slip: 351, hdr: 300, sy: 358, name: 520, line: [584, 37], gap: 40 });
const share = (lang) => wide({ lang, W: 1200, H: 630, M: 56, f: .7, top: 44, row: 232, slip: 310, hdr: 288, sy: 356, name: 512, line: [576, 35], gap: lang === 'zh' ? 37 : 38 });
const banner = (theme) => wide({ theme, W: 1280, H: 488, M: 40, f: .58, top: 36, row: 200, slip: 530, hdr: 250, sy: 306, name: 442, gap: 44 });
