/* The preview page: draws every piece from the same sources as export.ps1 and lets the ones play that are also exported as videos. */
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)], root = document.documentElement;
const picture = (file) => `<img src="${link(file)}" alt="">`;
/* what stands in each place */
const DRAW = {
  safe: () => ad('zh', 'story').replace('</svg>', `<g fill="${INK}" opacity=".2">${rect(0, 0, 1440, 358, INK)}${rect(0, 1664, 1440, 896, INK)}</g></svg>`),
  card: () => cover() + picture('site/card-dots.png'),
  social, 'banner-light': () => banner(LIGHT), 'banner-dark': () => banner(DARK),
};
for (const l of ['zh', 'en']) Object.assign(DRAW, { [`poster-${l}`]: () => poster(l), [`article-${l}`]: () => article(l), [`share-${l}`]: () => share(l) }, ...['feed', 'tall', 'square', 'story'].map((k) => ({ [`${k}-${l}`]: () => ad(l, k) })));
for (const [k, d] of Object.entries({ 'panel-ok': () => panels('ok'), 'panel-lost': () => panels('lost'), 'repair-1': () => repair(1), 'repair-2': () => repair(2), 'repair-3': () => repair(3), levels, screenshot: shot })) DRAW[k] = d;
/* the project page, from the same words as export\website\page\entry.txt */
const two = (pair, tag, cls = '') => pair.map((t, i) => `<${tag}${cls} lang="${i ? 'zh-Hans' : 'en'}">${t}</${tag}>`).join(''), sheet = (d, more = '') => `<button class="sheet bare" data-d="${d}"${more}></button>`;
$('.pp').innerHTML = `<div class="two">${two(PAGE.intro, 'p', ' class="lead"')}</div><dl>${PAGE.facts.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('')}</dl>`
  + PAGE.sections.map((x) => `<div class="part"><div class="two">${[0, 1].map((i) => `<div lang="${i ? 'zh-Hans' : 'en'}"><h4>${x.title[i]}</h4><p>${x.text[i]}</p></div>`).join('')}</div><div class="media${x.rows ? ' rows' : ''}">${x.pictures.map(([d, span, , words]) => `<figure style="--s:${span}">${sheet(d)}${words ? `<figcaption>${two(words, 'span')}</figcaption>` : ''}</figure>`).join('')}</div>${x.note ? `<p class="note">${two(x.note, 'span')}</p>` : ''}</div>`).join('');

$$('img[data-src]').forEach((e) => { e.src = link(e.dataset.src); });
$$('.icons').forEach((e) => e.append(...ICON_SIZES.map((s) => { const c = iconCanvas(e.dataset.k, s); c.style.width = c.style.height = `${s}px`; return c; })));
const NAMES = { poster: ['海报', 'Poster'], feed: ['广告 4:5', 'Ad 4:5'], story: ['广告 9:16', 'Ad 9:16'], safe: ['9:16 里会被盖住的地方', 'The covered parts of 9:16'], tall: ['广告 3:4', 'Ad 3:4'], square: ['广告 1:1', 'Ad 1:1'], article: ['公众号大封面', 'Cover of a WeChat article'], card: ['网站卡片', 'Card of the website'], social: ['仓库预览图', 'Preview of the repository'], banner: ['README 横图', 'Banner of the README'], share: ['分享图', 'Picture of a shared link'], panel: ['面板', 'Panel'], repair: ['修复', 'Repair'], levels: ['两块屏的亮度', 'Brightness of the two screens'], screenshot: ['HDR 截图', 'Screenshot in HDR'] };
const nameOf = (d, l) => { const [k, which] = d.split('-'), n = NAMES[k][l === 'zh' ? 0 : 1], t = { zh: ['中文', 'Chinese'], en: ['英文', 'English'], light: ['浅色', 'light'], dark: ['深色', 'dark'] }[which]; return t ? `${n}${l === 'zh' ? '，' : ', '}${t[l === 'zh' ? 0 : 1]}` : n; };

/* One clock for everything that moves. A piece stands still while it is out of sight, and the whole page rests when nobody has touched it
   for two minutes: a tab that is left open must not keep the computer busy. The next movement of the mouse wakes it. */
const quiet = matchMedia('(prefers-reduced-motion: reduce)').matches, moving = new Map(), seen = new Set(); let on = !quiet, clock = 0, last = 0;
const eye = new IntersectionObserver((list) => list.forEach((e) => (e.isIntersecting ? seen.add(e.target) : seen.delete(e.target))), { rootMargin: '80px' });
function fill(place, d, from) {
  place.innerHTML = DRAW[d](); $$('svg', place).forEach((s) => s.setAttribute('aria-hidden', 'true')); if (from === undefined && d !== 'card') return;
  const go = d === 'card' ? (t) => place.classList.toggle('dots', t % 6400 >= 3200) : ((m, f) => (t) => m(f + t))(motion(place.firstElementChild), +from);
  moving.set(place, go); go(clock);
}
$$('.sheet').forEach((b) => { b.type = 'button'; fill(b, b.dataset.d, b.dataset.from); if (moving.has(b)) eye.observe(b); });
const REST = 1000 * (+new URLSearchParams(location.search).get('rest') || 120); let touched = performance.now(), running = false;
const tick = (now) => { if (now - touched > REST) { running = false; return; } if (on) clock += Math.min(100, now - last); last = now; for (const [place, go] of moving) if (seen.has(place)) go(clock); requestAnimationFrame(tick); };
const wake = () => { touched = performance.now(); if (!running) { running = true; last = touched; requestAnimationFrame(tick); } };
for (const k of ['pointermove', 'pointerdown', 'wheel', 'scroll', 'keydown', 'touchstart', 'focus']) addEventListener(k, wake, { passive: true }); document.addEventListener('visibilitychange', wake); wake();

/* the language of the page; the pieces themselves are always there in both */
const T = { zh: { tag: 'zh-CN', title: '断了一行：整套物料', nav: '目录', play: '播放', pause: '暂停', open: (n) => `${n}，看大图`, big: '大图', old: '原来的三个方向' }, en: { tag: 'en', title: 'One row out: the whole set', nav: 'Contents', play: 'Play', pause: 'Pause', open: (n) => `${n}: see it large`, big: 'Large picture', old: 'The three directions from before' } };
let lang = 'zh';
const buttons = () => { $('#pause').textContent = on ? T[lang].pause : T[lang].play; };
function speak(l) { lang = l; const t = T[l]; root.dataset.l = l; root.lang = t.tag; document.title = t.title; $('nav').setAttribute('aria-label', t.nav); $('#big').setAttribute('aria-label', t.big); $('#old').setAttribute('aria-label', t.old); $('#old iframe').title = t.old; $$('.sheet').forEach((b) => b.setAttribute('aria-label', t.open(nameOf(b.dataset.d, l)))); buttons(); }
$('#lang').onclick = () => speak(lang === 'zh' ? 'en' : 'zh'); $('#pause').onclick = () => { on = !on; buttons(); };
speak(new URLSearchParams(location.search).get('l') === 'en' ? 'en' : 'zh');

/* the large picture: first as large as the window allows, a click for its real size, one more to close */
const big = $('#big'), hold = $('.hold', big), close = () => { big.close(); };
$$('.sheet').forEach((b) => { b.onclick = () => {
  hold.className = `hold${b.dataset.d === 'card' ? ' flip' : ''}`; fill(hold, b.dataset.d, b.dataset.from); const [, , w, h] = hold.firstElementChild.getAttribute('viewBox').split(' ').map(Number);
  const real = Math.max(w, { panel: 1152, repair: 1248 }[b.dataset.d.split('-')[0]] || 0), fit = Math.floor(Math.min(innerWidth - 32, (innerHeight - 32) * w / h, real)); big.style.setProperty('--fit', `${fit}px`); big.style.setProperty('--real', `${real}px`); big.className = ''; big.dataset.more = real > fit + 8 ? 'yes' : '';
  hold.style.cursor = big.dataset.more ? '' : 'zoom-out'; seen.add(hold); big.showModal(); big.scrollTop = 0;
}; });
hold.onclick = () => { if (big.dataset.more && !big.classList.contains('full')) big.classList.add('full'); else close(); };
big.onclick = (e) => { if (e.target === big) close(); }; $('.x', big).onclick = close;
big.addEventListener('close', () => { moving.delete(hold); seen.delete(hold); hold.innerHTML = ''; });

/* the earlier page with the three directions lies inside this one */
const old = $('#old');
$('#three').onclick = () => { const f = $('iframe', old), t = $('#directions').textContent.trim(); if (!f.src) f.src = t ? URL.createObjectURL(new Blob([Uint8Array.from(atob(t), (c) => c.charCodeAt(0))], { type: 'text/html' })) : $('#directions').dataset.file; old.showModal(); };
$('.x', old).onclick = () => old.close();

/* where we are */
const marks = $$('nav a'), parts = marks.map((a) => $(a.getAttribute('href')));
const where = () => { let k = 0; parts.forEach((p, i) => { if (p.getBoundingClientRect().top < innerHeight * .4) k = i; }); if (scrollY + innerHeight >= root.scrollHeight - 4) k = parts.length - 1; marks.forEach((a, i) => (i === k ? a.setAttribute('aria-current', 'true') : a.removeAttribute('aria-current'))); };
addEventListener('scroll', where, { passive: true }); addEventListener('resize', where); where();
