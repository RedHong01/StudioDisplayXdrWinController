/* The whole set: every file in export/, how large it is, and how it is drawn. export.ps1 goes through this list.
   w, h: the size in which it is drawn; scale: pixels for each of these; out: a file that is not a picture of the page. */
const LANGS = ['zh', 'en'];
async function wordmark() {                                                                // the name alone, as outlines, with nothing around it
  const make = async (x, y) => { const d = document.createElement('div'); d.innerHTML = svg(900, 300, 'en', latinName(x, y, 200)); stage.append(d); const e = await outline(d.firstChild, 2), b = e.querySelector('path').getBBox(); return [e.querySelector('path').getAttribute('d'), b, d]; };
  let [, b, d] = await make(20, 200); d.remove(); const r = await make(20 - b.x, 200 - b.y); r[2].remove(); b = r[1]; const W = +b.width.toFixed(2), H = +b.height.toFixed(2);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}" fill="${INK}"><title>${NAME.en}</title><path d="${r[0]}"/></svg>\n`;
}
async function outlined(markup, title) {                                                   // a drawing without any font: for a README
  const d = document.createElement('div'); d.innerHTML = markup; stage.append(d); const e = await outline(d.firstChild, 1); d.remove(); const [, , w, h] = e.getAttribute('viewBox').split(' ');
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" shape-rendering="crispEdges"><title>${title}</title>${e.innerHTML.replace(/ class="[^"]*"/g, '').replace(/<path /g, '<path shape-rendering="auto" ').replace(/><\/(rect|path)>/g, '/>').replace(/<g[^>]*><\/g>/g, '')}</svg>\n`;
}
/* where the name stands on the cover: x, y, width and height in the units of the cover */
async function nameBox() { const c = COVER, d = document.createElement('div'); d.innerHTML = svg(c.W, c.H, 'en', latinName(c.M, ...c.name)); stage.append(d); const b = (await outline(d.firstChild, 2)).querySelector('path').getBBox(); d.remove(); return [b.x, b.y, b.width, b.height].map((v) => +v.toFixed(1)); }
/* the words of the project page and the entry of the project, as code to be pasted into the website */
const pageCode = async () => {
  const s = (v) => JSON.stringify(v), pair = ([en, zh]) => `pair(${s(en)}, ${s(zh)})`, share = (v, all) => `${v} / ${all}`, c = COVER, name = await nameBox(), dir = 'assets/case-study/dropline';
  const items = (x) => x.pictures.map(([file, span, alt, words]) => `          { image: "${dir}/${file}.png", alt: ${s(alt)}, caption: ${words ? pair(words) : 'null'}, span: ${span} },`).join('\n');
  return `// Written by design/portfolio/source/export.ps1 from source/words.js. The page is on the website since 31 December 2026; its words are changed there now.

// The files, from design/portfolio/export into public/${dir}:
//   poster/poster-zh-web.png  as poster-zh.png      poster/poster-en-web.png  as poster-en.png
//   website/cover-web.png     as cover.png          website/page/*.png        with their own names
// and website/wordmark.svg as public/assets/case-study/title-logos/dropline.svg.
// Then the website's own scripts: optimize-lossless-images.mjs and measure-article-media.mjs.

// src/main.js, in the list projects. The date is the day it goes online.
{
  pageTitle: ${s(PAGE.title)},
  displayTitle: ${s(PAGE.subtitle)},
  date: "",
  path: ${s(PAGE.path)},
  navHash: "interaction",
  image: "${dir}/cover.png",
  titleLogo: "assets/case-study/title-logos/dropline.svg",
  pictureName: [${name.map((v, i) => share(v, i % 2 ? c.H : c.W)).join(', ')}],
  mediaBackground: "${PAPER}",
},

// src/project-pages.js
${s(PAGE.path)}: {
  summary: ${s(PAGE.summary)},
  intro: ${pair(PAGE.intro)},
  facts: ${s(PAGE.facts)},
  lead: { kind: "pictures", items: [
    { image: "${dir}/poster-zh.png", alt: "The poster in Chinese", caption: null, span: 6 },
    { image: "${dir}/poster-en.png", alt: "The poster in English", caption: null, span: 6 },
  ] },
  sections: [
${PAGE.sections.map((x) => `    {
      title: ${pair(x.title)},
      text: ${pair(x.text)},
      media: [{ kind: "pictures",${x.rows ? ' rows: true,' : ''} items: [
${items(x)}
        ]${x.note ? `, note: ${pair(x.note)}` : ''} }],
    },`).join('\n')}
  ],
},
`;
};
/* a picture that knows its own size */
const pic = (file, scale, draw) => { const [, w, h] = /viewBox="0 0 (\S+) (\S+)"/.exec(draw()); return { file, w: +w, h: +h, scale, draw }; };
const blob = (s) => new Blob([s], { type: 'image/svg+xml' }), png = (c) => new Promise((r) => c.toBlob(r, 'image/png'));
const SET = [
  ...LANGS.flatMap((l) => [
    { file: `poster/poster-${l}.png`, w: 1600, h: 2400, scale: 2, draw: () => poster(l) },
    { file: `poster/poster-${l}-web.png`, w: 1600, h: 2400, scale: 1, draw: () => poster(l) },
    { file: `poster/poster-${l}.pdf`, w: 1600, h: 2400, inches: [24, 36], draw: () => poster(l) },
    { file: `poster/poster-${l}.mp4`, w: 1200, h: 1800, film: {}, draw: () => poster(l) },
  ]),
  { file: 'website/cover.png', w: 1280, h: 720, scale: 2, draw: cover },
  { file: 'website/cover-web.png', w: 1280, h: 720, scale: 1, draw: cover },
  { file: 'website/wordmark.svg', out: async () => blob(await wordmark()) },
  ...LANGS.map((l) => ({ file: `website/share-${l}.png`, w: 1200, h: 630, scale: 1, draw: () => share(l) })),
  ...['ok', 'lost'].map((k) => pic(`website/page/panel-${k}.png`, 3, () => panels(k))),
  ...[1, 2, 3].map((k) => pic(`website/page/repair-${k}.png`, 3, () => repair(k))),
  pic('website/page/levels.png', 2, levels), pic('website/page/screenshot.png', 2, shot),
  { file: 'website/page/entry.txt', out: async () => new Blob([await pageCode()], { type: 'text/plain' }) },
  ...['app', 'setup'].flatMap((k) => [
    { file: `icons/${k}.ico`, out: () => icoFile(k) }, { file: `icons/${k}.svg`, out: () => blob(iconSvg(k) + '\n') },
    ...ICON_SIZES.map((s) => ({ file: `icons/${k}-${s}.png`, out: () => png(iconCanvas(k, s)) })),
  ]),
  { file: 'github/social-preview.png', w: 1280, h: 640, scale: 1, draw: social },
  { file: 'github/readme-light.svg', out: async () => blob(await outlined(banner(LIGHT), NAME.en)) },
  { file: 'github/readme-dark.svg', out: async () => blob(await outlined(banner(DARK), NAME.en)) },
  ...LANGS.flatMap((l) => [
    ...Object.entries({ 'feed-4x5': 'feed', 'tall-3x4': 'tall', 'story-9x16': 'story', 'square-1x1': 'square' }).map(([n, k]) => ({ file: `ads/${n}-${l}.png`, w: 1440, h: ADS[k].H, scale: 1, draw: () => ad(l, k) })),
    { file: `ads/article-cover-${l}.png`, w: 1800, h: 766, scale: 1, draw: () => article(l) },
    { file: `ads/feed-4x5-${l}.mp4`, w: 1440, h: 1800, film: { from: 1400 }, draw: () => ad(l, 'feed') },
    { file: `ads/story-9x16-${l}.mp4`, w: 1440, h: 2560, film: { from: 1400 }, draw: () => ad(l, 'story') },
  ]),
];
/* what export.ps1 calls */
const base64 = async (b) => { const a = new Uint8Array(await b.arrayBuffer()); let s = ''; for (let i = 0; i < a.length; i += 32768) s += String.fromCharCode(...a.subarray(i, i + 32768)); return btoa(s); };
const list = () => SET.map(({ file, w = 0, h = 0, scale = 1, inches, film, out }, i) => ({ i, file, w, h, scale, inches, kind: out || film ? 'data' : /pdf$/.test(file) ? 'pdf' : 'png' }));
const put = async (i) => { document.title = /-zh\.pdf$/.test(SET[i].file) ? `${NAME.zh} ${NAME.en} 海报` : `${NAME.en} poster`; stage.innerHTML = SET[i].draw(); await document.fonts.ready; await Promise.all([...stage.querySelectorAll('image')].map((e) => { const m = new Image(); m.src = e.href.baseVal; return m.decode(); })); await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))); return stage.innerHTML.length; };
const give = async (i) => { const s = SET[i]; if (s.out) return base64(await s.out()); stage.innerHTML = s.draw(); return base64(await film(stage.firstChild, s.w, s.h, s.film)); };
