// 八种语言的预览页。界面全部由原型自己的视图画出来，这里只排版面、管播放，写这一页的中文说明。
(() => {
  /* ---------- 检查得到的数，来自 design\ui-refresh\l10n\l10n.md 的“检查了什么”。重新量过，只改这一处；面板和窗口要留多高，也从这里取 ---------- */
  const FACTS = {
    date: '2026-12-30',                              // 哪一天量的
    texts: 562,                                      // 每种语言有多少条文字
    seen: { panels: 8887, windows: 1128, menus: 68 }, // 每种语言量过多少个面板、修复窗口、菜单
    limit: { panel: 752, tip: 63 },                  // 1280 × 800 的屏幕去掉任务栏还剩 752；Windows 的托盘提示最多 63 个字符
    panel: { zh: 719, en: 750, 'zh-Hant': 729, ja: 750, ko: 750, de: 750, fr: 750, es: 750 },  // 最高的面板
    window: { zh: 592, en: 618, 'zh-Hant': 592, ja: 603, ko: 592, de: 618, fr: 618, es: 618 }, // 最高的修复窗口
    tip: { zh: 47, en: 61, 'zh-Hant': 47, ja: 51, ko: 54, de: 63, fr: 63, es: 63 },            // 最长的托盘提示
    photos: 47,                                      // 每种语言看过多少种状态的图。一共有多少种，页面自己数
    wrap: 48                                         // 换行在 Windows 的程序里试过多少句
  };
  // 查过什么、没查过什么。情况变了，改这两段。F 是上面的数，X 是页面当场算出来的几样
  const CHECKED = (F, X) => [
    `每种语言 ${F.texts} 条文字，一条不缺，要填数字的地方都留着。`,
    `每种语言量了 ${X.n(F.seen.panels)} 个面板、${X.n(F.seen.windows)} 个修复窗口、${F.seen.menus} 个菜单，没有字被截掉，也没有字碰在一起。西文是用真的 EB Garamond 和 Courier Prime 量的。`,
    `最高的面板 ${X.high} 像素。1280 × 800 的屏幕去掉任务栏还有 ${F.limit.panel} 像素，放得下。`,
    `图标的提示最长 ${X.tip} 个字符，Windows 最多显示 ${F.limit.tip} 个。`,
    `一共 ${X.states} 种状态，每种语言看过 ${F.photos} 种的图。`,
    `换行在 Windows 的程序里试过 ${F.wrap} 句。繁体中文和日语跟这里一样；韩语的词会从中间断开，程序里已经处理。`
  ];
  const OPEN = (F, X) => [
    '六种新译文都还没有母语者读过。审读过两轮，读的也是 Claude，不能代替母语者。',
    '没有在真的外接显示器上看过。这一页是浏览器里的原型，不是程序本身。',
    X.fonts,
    `另外 ${X.states - F.photos} 种状态只量过，没有看图。`
  ].filter(Boolean);

  const S = window.SDM, H = S.html, L8 = S.order, ZH = S.P.zh, none = () => {};
  const $ = (q, e = document) => e.querySelector(q), $$ = (q, e = document) => [...e.querySelectorAll(q)], put = (e, t) => { if (e.textContent !== t) e.textContent = t; };
  const press = (list, f) => list.forEach((b) => b.setAttribute('aria-pressed', !!f(b)));
  const CN = { zh: '简体中文', en: '英语', 'zh-Hant': '繁体中文', ja: '日语', ko: '韩语', de: '德语', fr: '法语', es: '西班牙语' };
  const CLS = { 'zh-Hant': 'lz-hant', ja: 'lja', ko: 'lko', en: 'la', de: 'la', fr: 'la', es: 'la' };
  // 语言的名字、别种语言的字：都用那种语言自己的字体
  const nm = (l) => `<span class="nm8" data-l="${l}" lang="${S.T[l].tag}">${S.T[l].name}</span>`, x8 = (l, t) => `<span class="x8 ${CLS[l] || ''}" lang="${S.T[l].tag}">${t}</span>`;
  const GO = '<button class="pl-go"><svg viewBox="0 0 16 16" aria-hidden="true"><path class="p1" fill="currentColor" d="M3 2h4v12H3zM9 2h4v12H9z"/><path class="p2" fill="currentColor" d="M3 1l11 7-11 7z"/></svg></button>';
  const max = (o, L = L8) => Math.max(...L.map((l) => o[l]));

  /* ---------- 一种状态的一张画 ---------- */
  const state = (k, l) => { const [s, next] = S.AT[k]; return { ...S.reach(s, { next, lang: l }), panel: true, menu: 0 }; };
  // 修到一半的几种，停在哪一毫秒
  const LIVE = { undo: ['failed', 20600], run: ['one', 6900], stuck: ['one', 5200], ending: ['one', 5200], softing: ['one', 5200], stuckQuit: ['one', 5200] };
  const live = (k, l) => (LIVE[k] ? S.speak(l, () => S.at(...LIVE[k], S.how(state(k, l)))) : null);
  const winOf = (k, l) => {
    if (k === 'noLum') return S.speak(l, () => S.finish('one', { end: 'done', text: 'noLum' }));
    const [at, ask, more] = { ask: ['failed', 'repair'], stop: ['stuck', 'stop'], askSoft: ['softing', 'soft', { ending: '' }] }[k] || [k, ''];
    return S.winModel({ ...state(at, l), ...more, panel: false, win: true, ask, at: ask ? 'win' : 'panel' }, live(at, l));
  };
  const menuOf = (k, l) => S.menuModel(k === 'low' ? { ...state('ok', l), menu: 2 } : k === 'leave' ? { ...state('run', l), leave: true } : state(k, l))[k === 'low' ? 1 : 0];
  const stuck = S.T.zh.need.stuck[0], name = (k) => ({ leave: S.T.zh.ask.quitRun[2], stuck, stuckQuit: stuck.replace(/了$/, '') + '时退出' }[k] || ZH.state[k]); // 界面里有的说法从文字表取，不会和界面对不上
  // 某种外壳在某种语言里有多宽，向样式表要，不在这里另写一份
  const wide = ((memo) => (cls, l) => memo[cls + l] || (memo[cls + l] = (() => { const e = H(`<div class="shell ${cls}" data-l="${l}" style="position:absolute;visibility:hidden"></div>`); document.body.append(e); const w = e.offsetWidth; e.remove(); return w; })()))({});

  /* ---------- 窄窗口：修复窗口缩得太小，字看不清，下面再用正常大小写一遍 ---------- */
  const root = document.documentElement, slim = matchMedia('(max-width: 720px)');
  const sayer = (l = 'zh') => H(`<p class="say8 x8 ${CLS[l] || ''}" lang="${S.T[l].tag}"></p>`), tongue = (e, l) => { e.className = `say8 x8 ${CLS[l] || ''}`; e.lang = S.T[l].tag; };

  /* ---------- 对准一处。格子画出来以后高度还会变，所以接着对，直到不再动；人一动手就不管了 ---------- */
  let goal = 0; const let8 = () => { goal++; root.style.overflowAnchor = ''; };
  ['wheel', 'touchstart', 'pointerdown', 'keydown'].forEach((t) => addEventListener(t, let8, { capture: true, passive: true }));
  const aim = (e, want, smooth) => {
    const id = ++goal, t0 = performance.now(); let calm = 0, free = !smooth, y = null; root.style.overflowAnchor = 'none';
    if (smooth) { const end = () => { free = true; }; addEventListener('scrollend', end, { once: true }); setTimeout(end, 1500); }
    const step = () => {
      if (id !== goal) return;
      if (free) {
        const last = root.scrollHeight - innerHeight; if (y !== null && Math.abs(scrollY - y) > 2 && !(scrollY < y && scrollY >= last - 2)) { let8(); return; } // 位置自己变了：人在拖滚动条，让给他
        const off = e.isConnected ? e.getBoundingClientRect().top - want() : 0, end = off > 0 ? scrollY >= last - 1 : scrollY <= 0; if (Math.abs(off) > 1 && !end) { scrollBy({ top: off, behavior: 'instant' }); calm = 0; } else calm++; y = scrollY;
      }
      if (calm < 30 && performance.now() - t0 < 5000) requestAnimationFrame(step); else root.style.overflowAnchor = '';
    }; step();
  };

  /* ---------- 会自己往下走的地方：看得见、没暂停、页面在前台，才走 ---------- */
  const loop = (el, st, step, threshold) => {
    const tick = () => { cancelAnimationFrame(st.id); st.last = 0; if (st.on && st.seen && !document.hidden) st.id = requestAnimationFrame(frame); };
    const frame = (t) => { if (!st.on || !st.seen || document.hidden) return; const d = st.last ? Math.max(0, Math.min(80, t - st.last)) : 0; st.last = t; step(d); st.id = requestAnimationFrame(frame); };
    new IntersectionObserver((l) => { st.seen = l[l.length - 1].isIntersecting; tick(); }, { threshold }).observe(el); document.addEventListener('visibilitychange', tick);
    return tick;
  };
  const switchable = (el, st, tick) => { const b = $('.pl-go', el), go = (on) => { st.on = on; el.classList.toggle('off', !on); b.setAttribute('aria-label', on ? ZH.pl.pause : ZH.pl.play); b.title = on ? ZH.pl.pause : ZH.pl.play; tick(); }; b.onclick = () => go(!st.on); return go; };

  /* ---------- 一 八种语言，同一个时刻 ---------- */
  const sameView = (host) => {
    const END = 5600, SC = {
      panel: [['ok', 4200], ['run', 0], ['done', 4200], ['lost', 5000], ['replug', END], ['reboot', END], ['lid', END], ['failed', END], ['turnon', END], ['gone', END], ['dark', 5000], ['out', 5000], ['stopped', 5000]],
      win: [['run', 0], ['done', 4200], ['lost', END], ['replug', END], ['reboot', END], ['lid', END], ['failed', END], ['turnon', END], ['gone', END], ['dark', END], ['out', 5000]],
      menu: [['ok', 4200], ['run', 4200], ['leave', 4200], ['perm', 4200], ['out', 4200], ['stopped', 4200]]
    };
    // 这一排要放在一行里，几个长的名字写短一点
    const SHORT = { turnon: 'HDR 没打开', gone: '外屏没回来', dark: '外屏没亮', out: '外屏没接', stopped: '亮度键停了' };
    const SETS = { all: [], cjk: L8.filter((l) => S.T[l].cjk), latin: L8.filter((l) => !S.T[l].cjk) }, st = { mode: 'panel', sel: [], k: 'ok', x: 0, on: !S.still, seen: false, last: 0, id: 0, drawn: 0, both: false }, cells = {};
    const el = H(`<div class="pl"><div class="ctl8">
        <div><span class="cap8">看</span><div class="seg mo8" role="group" aria-label="看什么"><button data-m="panel">${ZH.groups[0]}</button><button data-m="win">${ZH.groups[1]}</button><button data-m="menu">${ZH.groups[2]}</button></div></div>
        <div><span class="cap8">比较</span><div class="seg set8" role="group" aria-label="比较哪几种"><button data-s="all">全部</button><button data-s="cjk">中日韩</button><button data-s="latin">西文</button></div><div class="seg pick8" role="group" aria-label="挑语言">${L8.map((l) => `<button data-l="${l}" lang="${S.T[l].tag}" title="${CN[l]}">${S.T[l].name}</button>`).join('')}</div></div></div>
      <div class="sc8">${GO}<div class="seg" role="group" aria-label="状态"></div></div><p class="still8"></p><div class="st8"></div></div>`);
    host.replaceChildren(el); const box = $('.st8', el), row = $('.sc8 .seg', el), shown = () => (st.sel.length ? st.sel : L8), scenes = () => SC[st.mode], len = () => scenes().find(([k]) => k === st.k)[1] || S.runs.one.len;
    const cell = (l) => {
      const id = st.mode + ' ' + l; if (cells[id]) return cells[id];
      const v = { panel: S.panelView, win: S.repairView, menu: S.menuView }[st.mode](none), sub = st.mode === 'menu' ? S.menuView(none) : null, e = H(`<figure class="c8"><figcaption>${nm(l)}<span class="mono mut"></span></figcaption><div class="v8"></div></figure>`), say = st.mode === 'win' ? sayer(l) : null;
      [v, sub].forEach((x) => { if (x) { x.el.inert = true; e.lastChild.append(x.el); } }); if (sub) sub.el.classList.add('low8'); if (say) e.append(say);
      return (cells[id] = { e, v, sub, say });
    };
    const show = (cut) => shown().forEach((l) => {
      const c = cell(l), run = st.k === 'run' && st.mode !== 'menu', a = run || st.mode === 'panel' ? state(st.k, l) : null, m = run ? S.speak(l, () => S.at('one', Math.min(st.x, S.runs.one.len - 1), S.how(a))) : null;
      const f = () => { if (st.mode === 'panel') c.v.set(S.panelModel(a, m)); else if (st.mode === 'win') { const w = run ? S.winModel({ ...a, panel: false, win: true }, m) : winOf(st.k, l); c.v.set(w); put(c.say, w.say); } else { const t = menuOf(st.k, l); c.v.set(st.both ? t.map((x) => (x !== '-' && x.sub ? { ...x, open: true } : x)) : t, l); if (st.both) c.sub.set(menuOf('low', l), l); } };
      if (cut) S.cut(c.v.el, f); else f();
    });
    // 文字以后改长了，比量过的还高：多留一点，页面不会跟着一高一低
    const room = () => { if (st.mode === 'menu') return; const h = Math.max(...shown().map((l) => cell(l).v.el.offsetHeight)); if (h > st.tall) { st.tall = h; box.style.setProperty('--hh', h); } };
    // 一排放几种、缩多小：先保证字还看得清，排数越少越好。放四种以上时，高度也算进去，屏幕够大就能一眼看全。一排只放得下一种，就用满宽度
    const layout = () => {
      const n = shown().length, W = box.clientWidth - 32, G = 20, cls = { panel: 'c', win: 'c-win', menu: 'mn' }[st.mode], w1 = Math.max(...shown().map((l) => wide(cls, l))), w2 = w1 + Math.max(...shown().map((l) => wide('mn low8', l))) - 1;
      const H8 = st.mode === 'panel' ? max(FACTS.panel, shown()) : st.mode === 'win' ? max(FACTS.window, shown()) : Math.max(...shown().map((l) => cell(l).v.el.offsetHeight));
      const across = (c, w) => (W - (c - 1) * G) / (c * w), down = (r) => ((innerHeight - 122 - r * 30 - (r - 1) * 22) / r) / H8, both = st.mode === 'menu' && n < 4 && across(n, w2) >= 0.75, w = both ? w2 : w1;
      const low = { panel: 0.72, win: 0.55, menu: 1 }[st.mode], ok = { panel: 0.6, win: n > 4 || n === 2 || W < 1100 ? 0.5 : 0.75, menu: both ? 0.75 : 0.9 }[st.mode]; let c = 1, k = 0, rows = 99;
      for (let t = 1; t <= Math.min(n, 6); t++) { const r = Math.ceil(n / t), z = Math.min(1, across(t, w), n > 4 && t > 1 ? Math.max(low, down(r)) : 1); if (t === 1 || (z >= ok && (r < rows || (r === rows && z > k)))) { c = t; k = z; rows = r; } } k = Math.floor(k * 1000) / 1000;
      if (both !== st.both) { st.both = both; shown().forEach((l) => { const x = cell(l); x.sub.el.hidden = !both; $('.v8', x.e).classList.toggle('two8', both); }); show(true); }
      shown().forEach((l) => { const e = cell(l).e, a = wide(cls, l), b = both ? wide('mn low8', l) : 0; e.style.setProperty('--cw', b ? a + b - 1 : a); put($('.mono', e), b ? `宽 ${a} 和 ${b}` : `宽 ${a}`); });
      const o = { '--nn': c, '--zz': k, '--ww': w, '--gg': Math.max(G, Math.min(36, (W - c * w * k) / Math.max(1, c - 1))) + 'px', '--hh': H8 };
      for (const p in o) box.style.setProperty(p, o[p]); st.tall = H8; room();
    };
    // 名字下面的线：长度真的变了才写，不是每一帧都写
    const mark = () => { const p = Math.round((st.on || st.x ? Math.min(1, st.x / len()) : 1) * 160) / 160; if (st.b && p !== st.p) { st.p = p; st.b.style.setProperty('--pp', p); } };
    const point = () => { press([...row.children], (b) => b.dataset.k === st.k); st.b = row.querySelector('[aria-pressed="true"]'); st.p = -1; mark(); };
    const pick = (k, cut) => { st.k = k; st.x = 0; st.drawn = 0; show(cut); room(); point(); };
    // 换了看什么、挑了别的语言：整个重摆一次
    const fresh = () => {
      const L = shown(); if (!scenes().some(([k]) => k === st.k)) { st.k = scenes()[0][0]; st.x = st.drawn = 0; }
      press($$('.mo8 button', el), (b) => b.dataset.m === st.mode); press($$('.set8 button', el), (b) => SETS[b.dataset.s].join() === st.sel.join()); press($$('.pick8 button', el), (b) => st.sel.includes(b.dataset.l));
      row.innerHTML = scenes().map(([k]) => `<button data-k="${k}">${SHORT[k] || name(k)}</button>`).join(''); st.both = false;
      box.replaceChildren(...L.map((l) => { const c = cell(l); if (c.sub) { c.sub.el.hidden = true; $('.v8', c.e).classList.remove('two8'); } return c.e; })); show(true); layout(); point();
    };
    const tick = loop(box, st, (d) => {
      st.x += d; if (st.x >= len()) { const L = scenes(); pick(L[(L.findIndex(([k]) => k === st.k) + 1) % L.length][0]); return; }
      if (st.k === 'run' && st.mode !== 'menu' && st.x - st.drawn > 80) { st.drawn = st.x; show(); room(); } mark();
    }, 0.05), go = switchable(el, st, tick);
    $('.mo8', el).onclick = (e) => { const b = e.target.closest('button'); if (b && b.dataset.m !== st.mode) { st.mode = b.dataset.m; fresh(); } };
    $('.set8', el).onclick = (e) => { const b = e.target.closest('button'); if (b) { st.sel = [...SETS[b.dataset.s]]; fresh(); } };
    // 从“全部”里点一种：它和简体中文并排。再点别的就加进来，再点一次就去掉，去光了回到全部
    $('.pick8', el).onclick = (e) => { const b = e.target.closest('button'); if (!b) return; const l = b.dataset.l, s = new Set(st.sel); if (!s.size) { s.add('zh'); s.add(l === 'zh' ? 'en' : l); } else if (s.has(l)) s.delete(l); else s.add(l); st.sel = s.size === L8.length ? [] : L8.filter((x) => s.has(x)); fresh(); };
    row.onclick = (e) => { const b = e.target.closest('button'); if (b) pick(b.dataset.k); };
    fresh(); go(st.on); new ResizeObserver(layout).observe(host); addEventListener('resize', layout);
    return { st, go, pick, fresh, show, box };
  };

  /* ---------- 二 修复过程：一种语言放完，接着放下一种 ---------- */
  const filmView = (host, turn) => {
    const W = ZH.pl, names = Object.keys(S.films), st = { film: 'one', x: 0, on: !S.still, seen: false, last: 0, id: 0, lang: 'zh', after: 'lang' };
    const el = H(`<div class="pl"><div class="seg pl-films" role="group" aria-label="${W.group}">${names.map((n) => `<button data-n="${n}">${ZH.films[n]}</button>`).join('')}</div>
      <div class="stage"><div class="dark" aria-hidden="true"><span>${ZH.sys.black}</span></div></div>
      <div class="pl-bar">${GO}<div class="pl-track" role="slider" tabindex="0" aria-label="${W.track}" aria-valuemin="0" aria-valuemax="100"><span class="marks"></span><i class="b"></i><i class="t"></i></div><span class="mono pl-time"></span></div>
      <div class="ctl8"><div><span class="cap8">放完以后</span><div class="seg af8" role="group" aria-label="放完以后"><button data-a="lang">轮流换语言</button><button data-a="film">轮流换结局</button><button data-a="same">重放这一个</button></div></div></div><p class="still8"></p></div>`);
    host.replaceChildren(el); const stage = $('.stage', el), track = $('.pl-track', el), time = $('.pl-time', el), view = S.repairView(none), say = sayer(), film = () => S.films[st.film]; let tall = max(FACTS.window); view.el.inert = true; stage.prepend(view.el); stage.after(say);
    const show = () => {
      const f = film(), p = f.find((q) => st.x < q.from + q.len) || f[f.length - 1], m = S.speak(st.lang, () => p.at(st.x - p.from)), g = S.runs[m.rec].guess, h = (view.set(m), parseFloat(view.el.style.height) || 0); put(say, m.say); if (h > tall) { tall = h; stage.style.setProperty('--hh', h); }
      stage.classList.toggle('black', !!m.black); track.style.setProperty('--p', st.x / f.len); track.setAttribute('aria-valuenow', Math.round(st.x / f.len * 100)); track.setAttribute('aria-valuetext', m.word + S.T[st.lang].sep + m.title);
      put(time, m.kind === 'running' ? W.run(S.mmss(m.real), p.speed, g) : m.kind === 'waiting' ? W.wait : W.used(S.speak('zh', () => S.L().span(m.real)), g));
    };
    const cut = () => S.cut(view.el, show);
    const pick = (n) => {
      st.film = n; st.x = 0; const f = film(), marks = []; press($$('.pl-films button', el), (b) => b.dataset.n === n);
      f.forEach((p) => { let was = -2; for (let k = 0; k < p.len; k += 60) { const s = p.at(k).step; if (s !== was) { marks.push((p.from + k) / f.len); was = s; } } });
      $('.marks', el).innerHTML = marks.map((m) => `<i style="left:${m * 100}%"></i>`).join(''); cut();
    };
    const after = (a) => { st.after = a; press($$('.af8 button', el), (b) => b.dataset.a === a); };
    const tick = loop(stage, st, (d) => {
      st.x += d; if (st.x < film().len) { show(); return; }
      if (st.after === 'lang') { st.x = 0; turn(L8[(L8.indexOf(st.lang) + 1) % L8.length]); } else if (st.after === 'film') pick(names[(names.indexOf(st.film) + 1) % names.length]); else st.x = 0;
      cut(); view.open();
    }, 0.25), go = switchable(el, st, tick), jump = (x) => { st.x = Math.max(0, Math.min(film().len - 1, x)); cut(); };
    $('.pl-films', el).onclick = (e) => { const b = e.target.closest('button'); if (b) { pick(b.dataset.n); view.open(); go(true); } };
    $('.af8', el).onclick = (e) => { const b = e.target.closest('button'); if (b) { after(b.dataset.a); go(true); } };
    stage.onclick = () => go(!st.on); let was = false; const at = (e) => { const r = track.getBoundingClientRect(); jump((e.clientX - r.left) / r.width * film().len); };
    track.addEventListener('pointerdown', (e) => { track.setPointerCapture(e.pointerId); was = st.on; go(false); at(e); });
    track.addEventListener('pointermove', (e) => { if (track.hasPointerCapture(e.pointerId)) at(e); }); track.addEventListener('pointerup', () => { if (was) go(true); });
    track.addEventListener('keydown', (e) => { const d = { ArrowRight: 1000, ArrowLeft: -1000, PageUp: 4000, PageDown: -4000 }[e.key]; if (d) jump(st.x + d); else if (e.key === ' ') go(!st.on); else if (e.key === 'Home') jump(0); else if (e.key === 'End') jump(film().len); else return; e.preventDefault(); });
    new ResizeObserver(() => { const side = getComputedStyle(stage); stage.style.setProperty('--zz', Math.min(1, Math.floor((stage.clientWidth - parseFloat(side.paddingLeft) - parseFloat(side.paddingRight)) / max(Object.fromEntries(L8.map((l) => [l, wide('c-win', l)]))) * 1000) / 1000)); }).observe(host); stage.style.setProperty('--hh', max(FACTS.window));
    pick('one'); after('lang'); go(st.on);
    // stay：有人选了语言，就不再替他换
    return { st, go, pick, jump, after, view, stay: () => { if (st.after === 'lang') after('film'); }, speak: (l) => { st.lang = l; tongue(say, l); cut(); } };
  };

  /* ---------- 三 试一试：桌面是原型的，下面那一行说明是这里写的 ---------- */
  // 示意的 Windows：各语言的 Windows 自己怎么说。[开始, 开始菜单, 许可窗口的标题, 问题, 发布者, 是, 否]
  const WIN = {
    zh: ['开始', '开始菜单', '用户账户控制', '你要允许此应用对你的设备进行更改吗？', '已验证的发布者：Microsoft Windows', '是', '否'],
    en: ['Start', 'Start menu', 'User Account Control', 'Do you want to allow this app to make changes to your device?', 'Verified publisher: Microsoft Windows', 'Yes', 'No'],
    'zh-Hant': ['開始', '[開始] 功能表', '使用者帳戶控制', '您是否要允許此 App 變更您的裝置？', '已驗證的發行者: Microsoft Windows', '是', '否'],
    ja: ['スタート', 'スタート メニュー', 'ユーザー アカウント制御', 'このアプリがデバイスに変更を加えることを許可しますか?', '確認済みの発行元: Microsoft Windows', 'はい', 'いいえ'],
    ko: ['시작', '시작 메뉴', '사용자 계정 컨트롤', '이 앱이 디바이스를 변경할 수 있도록 허용하시겠어요?', '확인된 게시자: Microsoft Windows', '예', '아니요'],
    de: ['Start', 'Startmenü', 'Benutzerkontensteuerung', 'Möchten Sie zulassen, dass durch diese App Änderungen an Ihrem Gerät vorgenommen werden?', 'Verifizierter Herausgeber: Microsoft Windows', 'Ja', 'Nein'],
    fr: ['Démarrer', 'Menu Démarrer', 'Contrôle de compte d’utilisateur', 'Voulez-vous autoriser cette application à apporter des modifications à votre appareil\u00a0?', 'Éditeur vérifié\u00a0: Microsoft Windows', 'Oui', 'Non'],
    es: ['Inicio', 'Menú Inicio', 'Control de cuentas de usuario', '¿Quieres permitir que esta aplicación haga cambios en el dispositivo?', 'Editor comprobado: Microsoft Windows', 'Sí', 'No']
  };
  // 说明里提到按钮：先写那种语言的名字，再写中文。三个记号只在页面里用，画的时候换成对应的字体
  const key = (l, t, z) => (l === 'zh' ? `“${z}”` : `\ue000${t}\ue001${z}\ue002`), esc = (t) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;');
  const spell = (l, t) => esc(t).replace(/\ue000(.*?)\ue001(.*?)\ue002/g, (m, a, z) => `“<span class="q8">${x8(l, a)}</span>”（${z}）`);
  const GREY = [92, 74, 86, 58].map((w) => `<i class="ln8" style="width:${w}%"></i>`).join('');
  L8.forEach((l) => {
    const T = S.T[l], [start, startMenu, title, ask, by, yes, no] = WIN[l], uac = [title, ask, `Windows PowerShell<br>${by}`], ext = key(l, T.bright.ext, S.T.zh.bright.ext), W = ZH.where;
    S.P[l] = { ...ZH, sys: { ...ZH.sys, hint: '', start, startMenu, yes, no, close: T.win.close, noteClose: T.btn.close, uac: { repair: uac, auto: uac }, settings: [T.btn.settings, '', GREY], log: [T.btn.log, '', GREY], folder: [T.menu.folder, '', GREY] },
      where: { keyLap: W.keyLap, keyNone: W.keyNone, keyBad: W.keyBad, keyExt: [W.keyExt[0], `写着${ext}的提示是这个工具的，数字就是外屏现在的亮度。下面那条是 Windows 自己的，写的是内屏，随后会还原。`] } };
  });
  const parse = (h) => { const t = document.createElement('template'); t.innerHTML = h; return t.content; };
  // 现在在哪、能做什么。次序和原型里的一样，按钮名从当时的界面里取，不会和看到的不一样
  S.where = (a) => {
    const l = a.lang, T = S.T[l], Z = S.T.zh, b = (k, g = 'btn') => key(l, T[g][k], Z[g][k]), sys = (k) => key(l, S.P[l].sys[k], S.P.zh.sys[k]), k = S.kind(a), need = ['act', 'fail'].includes(S.tone(a, k)) || (k === 'plain' && !a.calm), out = a.cable !== 'in', hung = k === 'run' && a.stuck && !a.ending;
    const both = (f) => [f(a), f({ ...a, lang: 'zh' })], pair = ([m, z], q) => key(l, m[q].label, z[q].label), plug = `“${ZH.world['world:in']}”`;
    const wait = ['正在检查', '几秒钟就好，不用等在这里。'], cable = a.res === 'replug' && !a.gone ? ['线拔着', `先等 3 秒，再点桌面下面的${plug}。太快了，Windows 发现不了线断开过。`] : ['线拔着', `点桌面下面的${plug}，就接着检查。面板和窗口都可以关，图标会一直说明现在的情况。`];
    const stop = [Z.need.stuck[0], `点${b('stop')}就能停下。不管它也行，再过十分钟（这里是 30 秒）它自己停。`], ending = ['正在停下', '面板和窗口都可以关。停好以后，图标和通知会告诉你。'], bye = ['修好了，马上退出', `不想退出，就点图标，再点${b('stay')}。`];
    if (a.busy === 'restart') return ['Windows 正在重启', '等几秒。开机以后图标自己回来，结果会用通知告诉你。'];
    if (a.uac) return ['Windows 在问许可', `点${sys('yes')}就继续。点${sys('no')}或按 Esc，退回刚才那一步，什么都不会改。`];
    if (a.start) return ['开始菜单开着', '点“Studio Display”会直接打开面板。按 Esc 或点别处关掉。'];
    if (a.app === 'off') return ['已经退出', `点左下角的${sys('start')}，再点“Studio Display”，图标和面板就回来了。`];
    if (a.menu === 2) return ['菜单的第二层', `可以在这里换语言。点${b('back', 'menu')}或按 Esc 回到上一层，点别处全部关掉。`];
    if (a.menu) return ['右键菜单开着', `带 ✓ 的是开关，点一下就变，再点一下变回来。点${b('more', 'menu')}打开第二层，里面能换语言。按 Esc 或点别处关掉。`];
    if (a.panel) {
      const q = both((x) => S.speak(x.lang, () => S.askModel(x)));
      if (a.ask && a.at === 'panel' && q[0]) return ['等你确认', `点${pair(q, 'yes')}确认，点${pair(q, 'no')}或按 Esc 回到面板。`];
      // 正在检查这样的时候，点开过的那一行会先收着：真的看得见“收起”，才说它
      if (a.row && S.panelModel(a).rows.some((r) => r.id === a.row && r.can && r.body.includes(`data-do="row:${r.id}"`))) return ['展开了一行', `里面带下划线的都能点。再点一次这一行、点${b('fold')}，或按 Esc，就收起来。`];
      if (a.busy === 'bye') return bye; if (a.ending) return ending; if (hung) return stop; if (k === 'boot') return wait;
      if (k === 'run') return ['正在修复', `点${b('steps')}打开修复窗口。面板可以关，修复不会停，点图标随时回来看。`];
      // 展开的那一行里有主按钮，就说点它；标题用那一行自己的中文标题
      const m = both((x) => S.panelModel(x)), i = m[0].rows.findIndex((r) => r.body), look = (s) => (i < 0 ? [] : m.map((y) => $(s, parse(y.rows[i].body)))), btn = (s) => { const [x, z] = look(s); return x ? key(l, x.textContent, z.textContent) : ''; };
      const main = btn('.btn[data-do]'), other = btn('.lnk[data-do="only:both"], .lnk[data-do="keys:off"]'), head = look('h3')[1], n = m[0].rows.filter((r) => r.can).length;
      if (a.busy) return [a.busy === 'lum' ? '正在重新读亮度' : head ? head.textContent : '正在切换', '几秒钟就好，不用等在这里。']; if (a.cable === 'out') return cable;
      if (need) return ['等你处理', `${main ? `可以点${main}` : '照面板里写的做'}，或者点${b('accept')}先放下：颜色会退掉，以后随时能再修。`];
      if (main && head) return [head.textContent, `可以点${main}${other ? `，或者点${other}` : ''}。面板可以关，图标会一直说明现在的情况。`];
      return ['面板开着', `${n === 5 ? '五行都能点开' : `有 ${n} 行能点开`}${m[0].bright.on ? '，外屏的滑块能拖' : ''}。按 Esc、点别处，或再点一次图标，都会关上。`];
    }
    if (a.ext) return { settings: ['Windows 自己的显示设置', '这里只画了标题。真的窗口里可以开关 HDR、改分辨率、选用哪几台显示器。点右上角的叉关掉它。'], log: ['修复日志', '记事本会打开这一次修复的记录，这里只画了标题。点右上角的叉关掉它。'], folder: ['安装目录', '文件资源管理器会打开这个工具所在的文件夹，这里只画了标题。点右上角的叉关掉它。'] }[a.ext];
    if (a.win) {
      const m = both((x) => S.winModel(x)), find = (d) => ['primary', 'second'].find((q) => m[0][q] && m[0][q].do === d), close = find('win:close'), rest = find('accept');
      if (m[0].asking) return ['等你确认', `点${pair(m, 'primary')}确认，点${pair(m, 'second')}或按 Esc 回到刚才的画面。`];
      if (a.busy === 'bye') return bye; if (a.ending) return ending; if (hung) return stop; if (k === 'boot') return ['正在检查', '几秒钟就好，结果会写在这个窗口里。'];
      if (out && a.miss !== 'nopic') return a.cable === 'dark' ? ['外屏没有亮着', `点${b('only')}或${b('both')}，外屏就会亮。`] : a.cable === 'half' ? ['线接着，没有画面', '画面来了会自动接着检查。窗口可以关，图标会一直说明现在的情况。'] : cable;
      if (k === 'run') return ['修复窗口开着', `可以随时关掉，修复不会停。点图标，再点${b('steps')}，就能重新打开。`];
      if (rest) return ['修复窗口等你处理', `要做什么，窗口里写着。先不处理就点${pair(m, rest)}；关掉窗口也没关系，点图标还能看到。`];
      return ['修复窗口开着', `点${close ? pair(m, close) + '、' : ''}右上角的叉，或按 Esc 关掉。`];
    }
    if (a.note) return ['桌面上有一条通知', '点通知看结果。错过了也没关系，点图标一样能看到。'];
    if (a.busy === 'bye') return bye; if (a.ending) return ending; if (hung) return [Z.need.stuck[0], `点图标，再点${b('stop')}就能停下。不管它也行，再过十分钟（这里是 30 秒）它自己停。`];
    if (k === 'run') return ['正在后台修复', '点图标随时能看到走到哪一步。']; if (k === 'boot') return wait;
    return ['桌面', '左键点任务栏右边的图标打开面板，右键点它打开菜单。'];
  };
  // 最上面那一层里每个点得到的地方叫什么
  const labels = (a) => {
    const out = [], add = (x) => out.push(x), body = (h) => $$('[data-do]', parse(h)).forEach((b) => add(b.getAttribute('aria-label') || b.textContent));
    if (a.busy === 'restart') return out; const Y = S.P[a.lang].sys; if (a.uac) return [Y.yes, Y.no]; if (a.start) return out; if (a.app === 'off') return [Y.start];
    if (a.menu) return S.menuModel(a)[a.menu - 1].filter((x) => x !== '-' && !x.l).map((x) => x.label);
    if (a.panel) { const m = S.panelModel(a); m.rows.forEach((r) => { if (r.can) add(r.label); body(r.body); }); if (m.bright.act && !m.bright.act.wait) add(m.bright.act.label); (m.ask ? [m.ask.yes, m.ask.no] : m.links).forEach((x) => add(x.label)); return out; }
    if (a.win && !a.ext) { const m = S.winModel(a); return [...m.links, m.second, m.primary].filter(Boolean).map((x) => x.label); }
    return out;
  };
  const tryView = (host, world, tell, list, onChange) => {
    const W = S.knobs; world.innerHTML = `<span class="cap3">${ZH.world.cap}</span>${W.map((d) => `<button class="lnk" data-w="${d}">${ZH.world[d]}</button>`).join('')}<button class="lnk" data-key="-1">${ZH.world['key-1']}</button><button class="lnk" data-key="1">${ZH.world.key1}</button><label class="cap3"><span>${ZH.world.next}</span> <select>${S.nexts.map((k) => `<option value="${k}">${ZH.films[k]}</option>`).join('')}</select></label>`;
    tell.innerHTML = `<p class="now8" role="status"><b></b><span></span></p><div><button class="lnk" data-t="hold"></button><button class="lnk" data-t="reset">${ZH.sys.reset}</button></div>`;
    const next = $('select', world), line = $('.now8 span', tell), stop = $('[data-t="hold"]', tell); let held = false;
    // 桌面上的修复也能停住看：时间不往前走，窗口照样能点
    const runs = (a) => !!a.run && !a.other && !a.stuck && !a.ending, hold = (on) => { held = on; S.slow = on ? 1e9 : 1; S.mute = on; put(stop, on ? '接着修' : '停在这一刻'); };
    // 桌面要放得下最高的面板。文字以后改长了，放不下就自己长高，不把面板裁掉
    let tall = max(FACTS.panel) + 72; const grow = () => { const h = D ? Math.max(tall, D.V.panel.el.offsetHeight + 72, D.V.win.el.offsetHeight + 96) : tall; if (h > tall || !D) { tall = h; host.style.setProperty('--hh', h); } };
    const outside = (a) => { W.forEach((d) => { $(`[data-w="${d}"]`, world).disabled = !S.world[d](a); }); $$('[data-key]', world).forEach((b) => { b.disabled = !!a.uac || a.busy === 'restart'; }); next.value = a.next; };
    const words = (a) => { const seen = new Set(), z = a.lang === 'zh' ? [] : labels({ ...a, lang: 'zh' }), h = (z.length ? labels(a) : []).map((t, i) => (t === z[i] || seen.has(t) ? '' : (seen.add(t), `<span>${x8(a.lang, esc(t))}${z[i]}</span>`))).join(''), all = h && `<span>能点的：</span>${h}`; if (list.dataset.h !== all) { list.dataset.h = all; list.innerHTML = all; } };
    // 窄窗口里，修复窗口上的字在桌面下面用正常大小再写一遍
    const twin = sayer(), read = () => { if (!D || !slim.matches) return; const a = D.state, open = a.win && !a.uac; if (twin.lang !== S.T[a.lang].tag) tongue(twin, a.lang); put(twin, open ? S.winModel(a, D.live()).say : ''); };
    let D = null; grow(); D = S.desktop(host, { onChange: (a, d) => { outside(a); words(a); read(); stop.hidden = !runs(a); if (held && !runs(a)) hold(false); onChange(a, d); } }); hold(false);
    host.after(twin); new MutationObserver(read).observe($('.c-line', D.V.win.el), { childList: true, subtree: true }); slim.addEventListener('change', read);
    // 桌面最少要 480 宽，两层菜单才放得下；再窄，整张桌面一起缩小。窗口矮的时候也缩一点，图标、面板和下面那行字才能同时看见，但不小于 0.72。修复窗口比面板宽，窄的时候还要再缩
    const wins = max(Object.fromEntries(L8.map((l) => [l, wide('c-win', l)]))), scale = () => { const W = host.clientWidth, room = innerHeight - (parseFloat(root.style.getPropertyValue('--bar8')) || 52) - tell.offsetHeight, z = Math.floor(Math.min(1, W / 480, Math.max(0.72, room / tall)) * 1000) / 1000; host.style.setProperty('--dz', z); host.style.setProperty('--wz', Math.min(1, Math.floor((W / z - 24) / wins * 1000) / 1000)); }; new ResizeObserver(scale).observe(host); addEventListener('resize', scale); scale();
    const src = $('.hint', host), ro = new ResizeObserver(grow); ro.observe(D.V.panel.el); ro.observe(D.V.win.el);
    // 桌面看得见的时候，焦点不在它里面，按 Esc 也管用：下面那行字就是这么写的
    document.addEventListener('keydown', (e) => {
      if (e.key !== 'Escape' || e.defaultPrevented || (e.target.closest && e.target.closest('.dt, select'))) return; const r = $('.dt', host).getBoundingClientRect(), a = D.state;
      if (r.bottom > 160 && r.top < innerHeight - 160 && (a.uac || a.start || a.menu || a.panel || a.ext || a.win)) { e.preventDefault(); D.go('esc'); }
    });
    const say = () => { put($('.now8 b', tell), $('b', src).textContent); const h = spell(D.state.lang, $('span', src).textContent); if (line.dataset.h !== h) { line.dataset.h = h; line.innerHTML = h; } };
    new MutationObserver(say).observe(src, { childList: true, characterData: true, subtree: true }); say();
    world.onclick = (e) => { const b = e.target.closest('[data-w], [data-key]'); if (b) b.dataset.key ? D.press(+b.dataset.key) : D.go(b.dataset.w); }; next.onchange = () => { D.state = { ...D.state, next: next.value }; }; $('[data-t="reset"]', tell).onclick = () => D.go('reset'); stop.onclick = () => hold(!held);
    // 停住只管这张桌面。滚走以后就接着走，别的地方的动画不受影响
    new IntersectionObserver((l) => { if (held && !l[l.length - 1].isIntersecting) hold(false); }).observe(host);
    // 第一次滚到这里，面板自己打开，不留一张空桌面
    const io = new IntersectionObserver((l) => { if (!l[l.length - 1].isIntersecting) return; io.disconnect(); const a = D.state; if (a.app === 'on' && !a.panel && !a.menu && !a.win && !a.ext) D.state = { ...a, panel: true }; }, { threshold: 0.4 }); io.observe(host);
    return D;
  };

  /* ---------- 四 全部状态：先给每一格留好地方，滚到附近才画，一次只画几格 ---------- */
  const SETS = {
    panel: [['平时', 'ok row boot unread perm hdroff hdrbad nolum lapBad mode quit'], ['修之前', 'lost low ask denied missing other'], ['修的时候', 'run undo stuck ending softing stuckQuit'], ['修完要你动手', 'replug wait3 back3 quick replugUsb reboot reboot2 replug3 turnon lid multi gone'], ['没有修好', 'failed failed2 failed3 failedLum no5k limit broken brokenBoot'], [S.T.zh.btn.accept, 'calm calmLow calmLum soft softBad'], ['线和外屏', 'out finding nofind half cut cut2 dark darkNow darkBad'], ['两块屏', 'both use2 moving bothBad'], ['亮度键', 'stopped keying keysBad keysOff']],
    win: [['修的时候', 'run stuck ending softing other stop askSoft'], ['修好了', 'done doneOff noLum noLumOff'], ['要你动手', 'replug replugUsb wait3 back3 recheck reboot lid multi turnon'], ['没有修好', 'failed failed2 failed3 failedLum no5k limit broken brokenBoot gone'], [S.T.zh.btn.accept, 'halt soft softBad mode'], ['线和外屏', 'cut away half dark'], ['修之前', 'look unread low lost2 ask']],
    menu: [['第一层', 'ok run leave perm'], ['第二层', 'low']],
    note: [['', 'auto done doneOff noLum noLumOff replug reboot lid multi failed no5k turnon limit broken gone stuck back backOff soft softBad halt first']],
    hud: [['', 'hudSdr hudBack hudMax hudBad']]
  };
  for (const g in SETS) SETS[g] = SETS[g].map(([n, k]) => [n, k.split(' ')]);
  const HUD = { hudSdr: ['sdr', 65], hudBack: ['back', 40], hudMax: ['sdr', 100], hudBad: ['bad', null] };
  // w 是没缩小时的宽，min 是最多缩到多小 [旁边放中文时, 不放时]，h 是还没画出来时先留的高
  const KIND = {
    panel: { name: ZH.groups[0], make: () => S.panelView(none), set: (v, k, l) => v.set(S.panelModel(state(k, l), live(k, l))), cap: name, w: (l) => wide('c', l), min: [0.7, 0.8], h: 640 },
    win: { name: ZH.groups[1], make: () => S.repairView(none), set: (v, k, l) => v.set(winOf(k, l)), say: (k, l) => winOf(k, l).say, cap: (k) => (k === 'stop' ? S.T.zh.ask.stop[0] : k === 'askSoft' ? S.T.zh.ask.soft[0] : name(k)), w: (l) => wide('c-win', l), min: [0.5, 0.7], h: 584 },
    menu: { name: ZH.groups[2], make: (k) => { const v = S.menuView(none); if (k === 'low') v.el.classList.add('low8'); return v; }, set: (v, k, l) => v.set(menuOf(k, l), l), cap: (k) => (k === 'low' ? S.T.zh.menu.more : name(k)), w: (l) => wide('mn', l), min: [0.9, 0.9], h: 330 },
    note: { name: ZH.groups[4], make: () => ({ el: H('<div class="nt"><b></b><span></span></div>') }), set: (v, k, l) => { const n = S.T[l].note[k]; v.el.dataset.l = l; v.el.lang = S.T[l].tag; v.el.firstChild.textContent = n[0]; v.el.lastChild.textContent = n[1]; }, cap: (k) => (k === 'auto' ? S.T.zh.sw.auto : name(k)), w: () => 276, min: [1, 1], h: 90 },
    hud: { name: '亮度提示', make: () => S.hudView(), set: (v, k, l) => { const L = S.T[l], [kind, value] = HUD[k]; v.set({ lang: l, name: L.bright.ext, label: kind === 'bad' ? L.hud.bad : L.bright[kind], value, bad: kind === 'bad' }); }, cap: name, w: (l) => wide('hud', l), min: [0.85, 0.9], h: 104 },
    tip: { name: '图标的提示' }
  };
  // 图标的提示：每种状态一句，旁边是同一种状态的中文。两边都一样的只留一句
  const tip = (k, l) => { const a = state(k, l), L = S.T[l]; return 'Studio Display XDR' + L.sep + (S.wordKey(a) === 'run' ? `${L.word.run} 48${S.X[l].unit}` : S.panelModel(a).line); };
  const tips = (l) => { const seen = new Set(); return SETS.panel.flatMap(([, ks]) => ks).map((k) => ({ id: S.iconKey(state(k, l)), t: tip(k, l), z: tip(k, 'zh') })).filter((x) => { const s = x.id + x.t + x.z; if (seen.has(s)) return false; seen.add(s); return true; }); };
  const sheetView = (host) => {
    const st = { g: 'panel', zh: true, lang: 'zh' }, near = new Set(), of = new Map(); let q = [], id = 0;
    const count = (g) => (g === 'tip' ? tips('zh').length : SETS[g].reduce((n, [, k]) => n + k.length, 0));
    host.innerHTML = `<div class="head8"><div class="top8"><div class="seg gr8" role="group" aria-label="看哪一类">${Object.keys(KIND).map((g) => `<button data-g="${g}">${KIND[g].name} <small>${count(g)}</small></button>`).join('')}</div><div class="with8"><span></span><button class="sw" role="switch" aria-label="对照简体中文"><i>开</i><i>关</i></button></div></div><div class="sub"></div></div><div class="sheet sh8"></div>`;
    const box = $('.sh8', host), sub = $('.sub', host), sw = $('.sw', host), bar = $('.head8', host), pair = () => st.zh && st.lang !== 'zh', want = () => st.lang + pair();
    const draw = (f) => {
      if (f.done === want()) return; f.done = want(); const K = KIND[st.g];
      const add = () => { const v = K.make(f.k); v.el.inert = true; f.p.append(v.el); if (K.say) f.p.append(v.say = sayer()); return v; }, set = (v, l) => { S.cut(v.el, () => K.set(v, f.k, l)); if (v.say) { tongue(v.say, l); put(v.say, K.say(f.k, l)); } };
      f.a = f.a || add(); set(f.a, st.lang); if (pair() && !f.b) { f.b = add(); set(f.b, 'zh'); } if (f.b) [f.b.el, f.b.say].forEach((e) => { if (e) e.hidden = !pair(); }); f.p.classList.add('ok8');
    };
    const work = () => { const t = performance.now(); id = 0; while (q.length && performance.now() - t < 10) { const f = q.shift(); if (near.has(f)) draw(f); } if (q.length) id = requestAnimationFrame(work); };
    const plan = (list) => { q.push(...list.filter((f) => f.done !== want() && !q.includes(f))); if (!id && q.length) id = requestAnimationFrame(work); };
    const io = new IntersectionObserver((l) => { l.forEach((x) => { const f = of.get(x.target); if (!f) return; if (x.isIntersecting) near.add(f); else near.delete(f); }); plan([...near]); }, { rootMargin: '700px 0px' });
    const fit = () => {
      // 窄窗口里两张上下放，左右放每张都太小
      const K = KIND[st.g], pile = slim.matches; box.classList.toggle('pile8', pile); if (!K.w) { box.style.setProperty('--nn', 1); return; }
      const cs = getComputedStyle(box), W = box.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight), two = pair(), a = K.w(st.lang), b = two ? K.w('zh') : 0, u = pile ? Math.max(a, b) : a + b, z = (c) => ((W - (c - 1) * 28) / c - (two && !pile ? 12 : 0)) / u; let c = 6; while (c > 1 && z(c) < K.min[two ? 0 : 1]) c--;
      const k = Math.min(1, Math.floor(z(c) * 1000) / 1000); box.style.setProperty('--nn', c); box.style.setProperty('--zz', k); box.style.setProperty('--eh8', (K.h + (pile && K.say ? 160 / k : 0)) * (pile && two ? 2 : 1));
    };
    const table = () => { box.replaceChildren(H(`<table class="tip8 wide8"><tbody>${tips(st.lang).map((x) => `<tr><td>${S.icon(x.id, 48)}</td><td class="t1" data-l="${st.lang}" lang="${S.T[st.lang].tag}">${x.t}</td><td>${pair() ? x.z : ''}</td><td>${x.t.length} 字符</td></tr>`).join('')}</tbody></table>`)); };
    const head = () => { press($$('.gr8 button', host), (b) => b.dataset.g === st.g); const zh = st.lang === 'zh'; put($('.with8 span', host), zh ? '现在选的就是简体中文' : '对照简体中文'); sw.hidden = zh; sw.setAttribute('aria-checked', st.zh); };
    // 换了一类：格子全部重新排，画还是等滚到了再画
    const make = () => {
      io.disconnect(); near.clear(); of.clear(); q = []; head(); fit(); sub.replaceChildren(); if (st.g === 'tip') { table(); return; }
      const K = KIND[st.g], all = []; SETS[st.g].forEach(([n, ks]) => {
        if (n) { const h = H(`<h4>${n}</h4>`); all.push(h); sub.append(H(`<span><button class="lnk">${n}</button> <small>${ks.length}</small></span>`)); sub.lastChild.firstChild.onclick = () => leap(h); }
        ks.forEach((k) => { const e = H(`<figure><figcaption>${K.cap(k)}</figcaption><div class="p8"></div></figure>`), f = { k, p: e.lastChild }; of.set(e, f); all.push(e); });
      });
      box.replaceChildren(...all); of.forEach((f, e) => io.observe(e));
    };
    const again = () => { head(); fit(); if (st.g === 'tip') table(); else plan([...near]); };
    // 换语言、开关中文以后，列数和高度都会变：正在看的那一格留在原处，不把人带到别的地方去
    const cells = () => [...box.querySelectorAll('figure, h4, tr')], at = (e) => e.getBoundingClientRect();
    const keep = (change) => {
      const edge = Math.max(at($('#bar')).bottom, at(bar).bottom), b = at(box); if (b.top > edge - 30 || b.bottom < edge + 30) { change(); return; }
      const L = cells(); let i = L.findIndex((e) => at(e).top > edge - 10); if (i < 0 || at(L[i]).top > innerHeight - 120) i = L.findIndex((e) => at(e).bottom > edge + 40);
      const t = Math.max(edge + 14, at(L[i]).top); change(); const e = cells()[i]; if (e) aim(e, () => t);
    };
    $('.gr8', host).onclick = (e) => { const b = e.target.closest('button'); if (!b || b.dataset.g === st.g) return; st.g = b.dataset.g; make(); if (host.getBoundingClientRect().top < 0) leap($('#all'), true); };
    sw.onclick = () => keep(() => { st.zh = !st.zh; again(); });
    // 影片轮到下一种语言时，这一节多半还看不见：先记着，快滚到了再换。不然它一变高变矮，下面几节都跟着动
    let close = false, later = ''; const change = (l) => { later = ''; if (l !== st.lang) keep(() => { st.lang = l; again(); }); };
    new IntersectionObserver((l) => { close = l[l.length - 1].isIntersecting; if (close && later) change(later); }, { rootMargin: '900px 0px' }).observe(host);
    make(); new ResizeObserver(fit).observe(host); new ResizeObserver(() => root.style.setProperty('--head8', (getComputedStyle(bar).position === 'sticky' ? bar.offsetHeight : 0) + 'px')).observe(bar);
    return { st, near, get left() { return q.length; }, speak: (l, wait) => { if (wait && !close) later = l; else change(l); }, settle: () => { if (later) change(later); }, group: (g) => { st.g = g; make(); }, zh: (on) => { st.zh = on; again(); }, all: () => { near.clear(); of.forEach((f) => { near.add(f); draw(f); }); return of.size; } };
  };

  /* ---------- 五 色带上的字：让面板把色带画好，再把那一条拿下来 ---------- */
  const wordsView = (host) => {
    const all = S.T.zh.word, uniq = new Map(), tone = {}, ORDER = ['none', 'run', 'done', 'act', 'fail', 'calm', 'off'];
    for (const k in S.AT) { const a = state(k, 'zh'), w = S.wordKey(a); tone[w] = tone[w] || S.tone(a); } for (const k in all) tone[k] = tone[k] || (S.ends[k] || [])[1] || 'calm';
    for (const k in all) { const id = L8.map((l) => S.T[l].word[k]).join('|'); if (!uniq.has(id)) uniq.set(id, k); }
    const list = [...uniq.values()].sort((a, b) => ORDER.indexOf(tone[a]) - ORDER.indexOf(tone[b]));
    // 颜色是什么意思：直接用色带自己的颜色画小方块，浅色深色都对得上
    const KEY = [['none', '平时和正在修复'], ['done', '刚修好'], ['act', '要你动手'], ['fail', '没有修好'], ['calm', '能用，有一项停着'], ['off', '外屏没有画面，字是灰的']];
    host.innerHTML = `<p class="key8">${KEY.map(([t, w]) => `<span><i class="c-ban" data-tone="${t}"></i>${w}</span>`).join('')}</p><p class="roll8" hidden>一行放不下，表格可以左右滑动。</p><div class="far8"><table class="w8"><tbody>${L8.map((l) => `<tr data-r="${l}"><th scope="row">${nm(l)}</th>${list.map((k) => `<td><span class="vh" lang="${S.T[l].tag}">${S.T[l].word[k]}</span></td>`).join('')}</tr>`).join('')}</tbody></table></div>`;
    const tb = $('table', host); let left = [...L8], id = 0;
    const row = (l) => { const v = S.panelView(none), base = S.panelModel({ ...S.app0, lang: l, panel: true }), tds = $$(`tr[data-r="${l}"] td`, tb); list.forEach((k, i) => { S.quiet(() => v.set({ ...base, word: S.T[l].word[k], tone: tone[k], pct: null })); const s = v.el.cloneNode(false); s.removeAttribute('role'); s.removeAttribute('aria-label'); s.removeAttribute('tabindex'); s.setAttribute('aria-hidden', 'true'); s.append($('.c-ban', v.el).cloneNode(true)); tds[i].append(s); }); };
    const work = () => { id = 0; if (left.length) { row(left.shift()); id = requestAnimationFrame(work); } };
    // 缩到看不清以前就不再缩：窄窗口里字保持大小，表格自己左右滑，语言名字一直在
    const fit = () => { const side = slim.matches ? 76 : 92, z = (host.clientWidth - side) / list.length / 88, far = z < 0.34, b = far ? 0.44 : Math.min(0.58, Math.floor(z * 1000) / 1000); [['--bb', b], ['--bh', 292], ['--side', side + 'px']].forEach(([k, v]) => host.style.setProperty(k, v)); tb.style.width = Math.floor(side + list.length * 88 * b) + 'px'; $('.roll8', host).hidden = !far; tb.parentNode.classList.toggle('on', far); };
    new ResizeObserver(fit).observe(host); fit(); const io = new IntersectionObserver((l) => { if (l[l.length - 1].isIntersecting) { io.disconnect(); work(); } }, { rootMargin: '600px 0px' }); io.observe(host);
    return { list, tone, states: Object.keys(all).length, get left() { return left.length; } };
  };

  /* ---------- 六 术语和检查结果 ---------- */
  // 这台电脑有没有这个字体：有，后面垫什么字体都一样宽
  const has = ((c) => (f) => { const w = (g) => { c.font = `40px "${f}", ${g}`; return c.measureText('Qwerty il 0123 WM').width; }; return w('monospace') === w('serif'); })(document.createElement('canvas').getContext('2d'));
  // 想用的排在最前面，后面是代替的。次序和 fonts8.css、tokens.css 一样
  const LATIN = ['EB Garamond', 'Garamond Premier Pro', 'Garamond', 'Sitka Text', 'Georgia'], FONTS = { zh: ['Noto Serif SC', 'Source Han Serif SC', 'SimSun'], 'zh-Hant': ['Noto Serif TC', 'Source Han Serif TC', 'PMingLiU', 'Microsoft JhengHei UI'], ja: ['Noto Serif JP', 'Source Han Serif', 'Yu Mincho', 'MS PMincho', 'Yu Gothic UI'], ko: ['Noto Serif KR', 'Source Han Serif K', 'Batang', 'Malgun Gothic'], en: LATIN, de: LATIN, fr: LATIN, es: LATIN };
  const termsView = (host) => {
    const cut = (t) => t.split(/[，、,.。]/)[0], raw = (l) => JSON.stringify(window.L10N[l]);
    // [中文, 写在哪里, 从文字表里取哪一条]
    const TERMS = [['外屏', '面板', (T) => T.bright.ext], ['内屏', '面板', (T) => T.bright.lap], ['修复', '按钮', (T) => T.btn.repair], ['兼容画面', '图标的提示', (T) => cut(T.line.soft)], ['亮度键', '面板', (T) => T.row.keys], ['背光', '滑块下面', (T) => T.bright.back], ['重新插拔', '色带', (T) => T.word.replug], ['显示设置', 'Windows 的叫法', (T) => T.btn.settings]];
    // 句子里的全称。文字表里真的有，才写出来
    const LONG = { en: ['external display', 'laptop screen'], de: ['externer Monitor', 'Laptop-Bildschirm'], fr: ['écran externe', 'écran du portable'], es: ['pantalla externa', 'pantalla del portátil'] };
    const long = (l, i) => { const t = i < 2 && LONG[l] && LONG[l][i]; return t && raw(l).includes(t) ? `<small>${t}</small>` : ''; }, font = (l) => FONTS[l].find(has), want = (l) => FONTS[l][0];
    const miss = [...new Set(L8.map(want))].filter((f) => !has(f)), F = FACTS, mono = has('Courier Prime') ? '' : 'Courier Prime', ko = font('ko'), lack = [...miss, mono].filter(Boolean);
    const X = { states: Object.keys(S.AT).length, n: (v) => v.toLocaleString('en-US'), high: max(F.panel), tip: max(F.tip), fonts: lack.length ? `这台电脑没有装正式版要用的 ${lack.join('、')}。${miss.includes('Noto Serif KR') ? `韩文现在显示的是 ${ko || '系统的字体'}，是黑体，不是衬线字体。` : ''}${miss.includes('EB Garamond') ? `西文现在用 ${font('en') || '系统的字体'} 代替。` : ''}` : '' };
    host.innerHTML = `<h3 class="h8">术语</h3><table class="t8 terms8"><thead><tr><th scope="col">语言</th>${TERMS.map(([t, at]) => `<th scope="col">${t}<small>${at}</small></th>`).join('')}</tr></thead><tbody>${L8.map((l) => `<tr><td>${nm(l)}</td>${TERMS.map(([, , f], i) => `<td data-th="${TERMS[i][0]}">${x8(l, f(S.T[l]) + long(l, i))}</td>`).join('')}</tr>`).join('')}</tbody></table>
      <h3 class="h8">量出来的数</h3><table class="t8 nums8"><thead><tr><th scope="col">语言</th><th scope="col">文字<small>条</small></th><th scope="col">最高的面板<small>像素，上限 ${F.limit.panel}</small></th><th scope="col">最高的修复窗口<small>像素，平时 584</small></th><th scope="col">最长的图标提示<small>字符，上限 ${F.limit.tip}</small></th><th scope="col">这台电脑上用的字体<small>想用的没有装，就用代替的</small></th></tr></thead><tbody>${L8.map((l) => `<tr><td>${nm(l)}</td><td class="n8" data-th="文字，条">${F.texts}</td><td class="n8" data-th="最高的面板，像素">${F.panel[l]}</td><td class="n8" data-th="最高的修复窗口，像素">${F.window[l]}</td><td class="n8" data-th="最长的图标提示，字符">${F.tip[l] ?? '—'}</td><td class="f8" data-th="这台电脑上用的字体">${font(l) || '系统默认'}${font(l) === want(l) ? '' : `，代替 ${want(l)}`}</td></tr>`).join('')}</tbody></table>
      <div class="two8b"><div><h3 class="h8">查过的</h3><ul>${CHECKED(F, X).map((t) => `<li>${t}</li>`).join('')}</ul></div><div class="open8"><h3 class="h8">还没有查的</h3><ul>${OPEN(F, X).map((t) => `<li>${t}</li>`).join('')}</ul></div></div><p class="date8">这些数是 ${F.date} 量的。文字以后改了，要重新量。</p>`;
  };

  /* ---------- 整页 ---------- */
  const q = new URLSearchParams(location.search), fr = x8('fr', S.T.fr.btn.settings);
  const SEC = {
    same: ['八种语言，同一个时刻', '同一个时刻', `同一个状态用八种语言并排放，隔几秒自动换一个。只挑几种来比较，图会放大。德语、法语和西班牙语宽 24 像素，因为 Windows 自己的叫法在这三种语言里更长，例如“显示设置”在法语里是“${fr}”。`],
    film: ['修复过程', '', '一次修复从头放到尾，放完换下一种语言。在最上面选一种语言，就留在那一种。先后和秒数取自这台电脑的真实修复记录，只是放快了；标着“估计”的几种没有记录。'],
    try: ['试一试', '', '左键点右下角的图标打开面板，右键点它打开菜单。桌面下面写着现在能做什么，提到按钮时先写它在那种语言里的名字，再写中文。再下面的按钮模拟外面的事，例如拔掉雷雳线。灰色的 Windows 窗口是示意，只写标题。'],
    all: ['全部状态', '', '每种状态放两张：先是最上面选中的语言，再是简体中文。不想对照，可以把简体中文关掉。'],
    words: ['色带上的字', '', ''],
    terms: ['术语和检查结果', '术语和检查', '表里的词直接取自译文，和上面界面里看到的是同一份。小字是句子里用的全称。']
  }, IDS = Object.keys(SEC);
  IDS.forEach((k) => { put($(`#${k} h2`), SEC[k][0]); $(`#${k} header p`).innerHTML = SEC[k][2]; }); $('.rail nav').append(...IDS.map((k) => H(`<a href="#${k}">${SEC[k][1] || SEC[k][0]}</a>`)));
  $('#bar').innerHTML = `<span class="cap8">修复过程、试一试、全部状态的语言</span><div class="seg" role="group" aria-label="修复过程、试一试、全部状态用哪种语言">${L8.map((l) => `<button data-l="${l}" lang="${S.T[l].tag}" title="${CN[l]}">${S.T[l].name}</button>`).join('')}</div><button class="lnk toc8">目录</button>`;
  // 语言栏在窄窗口里会折成两行。跟着滚的东西都停在它下面，所以把它的高记下来
  const bar = $('#bar'), tall8 = () => root.style.setProperty('--bar8', bar.offsetHeight + (parseFloat(getComputedStyle(bar).top) || 0) + 'px'); new ResizeObserver(tall8).observe(bar); tall8();
  // 远的地方直接到，不一路滚过去：路上的格子就不用画
  const leap = (e, now) => {
    sheet.settle(); const jump = now || S.still || Math.abs(e.getBoundingClientRect().top) > innerHeight * 3, px = (x, k) => parseFloat(getComputedStyle(x)[k]) || 0;
    if (!jump) e.scrollIntoView({ behavior: 'smooth', block: 'start' }); aim(e, () => px(root, 'scrollPaddingTop') + px(e, 'scrollMarginTop'), !jump);
  };

  const theme = (t) => { const all = $$('.shell'); all.forEach((x) => x.classList.add('cut')); document.body.classList.remove('t-light', 't-dark'); document.body.classList.add('t-' + t); void document.body.offsetWidth; requestAnimationFrame(() => requestAnimationFrame(() => all.forEach((x) => x.classList.remove('cut')))); press($$('#theme button'), (b) => b.dataset.v === t); };
  $('#theme').onclick = (e) => { const b = e.target.closest('button'); if (b) theme(b.dataset.v); };

  // 第二到第四节只有一种语言：在顶上选、影片轮到、在程序自己的菜单里换，都是同一件事
  let lang = '', D = null; const at = (k) => $(`#${k} .out8`);
  const speak = (l, by) => {
    if (by !== 'film') film.stay(); if (l === lang) return; lang = l;
    press($$('#bar button'), (b) => b.dataset.l === l); film.speak(l); if (by !== 'app') { S.windows = l; D.state = { ...D.state, lang: l, follow: true }; } sheet.speak(l, by === 'film');
  };
  const same = sameView(at('same')), film = filmView(at('film'), (l) => speak(l, 'film')), sheet = sheetView(at('all'));
  D = tryView(at('try'), $('#world'), $('.tell8'), $('.pairs8'), (a) => { if (D && a.lang !== lang) speak(a.lang, 'app'); });
  $('#try').addEventListener('pointerdown', () => film.stay()); $('#try').addEventListener('keydown', () => film.stay()); // 正在用桌面，影片就不再换语言
  const words = wordsView(at('words')); termsView(at('terms'));
  $('#words header p').innerHTML = `面板和修复窗口的左边有一条色带，每种状态在上面挂一个词。${words.states} 种状态用了 ${words.list.length} 个词，有几种状态用同一个。中文、日语、韩语一个字一格往下挂，英语、德语、法语、西班牙语把整个词转 90 度。`;
  bar.onclick = (e) => { const b = e.target.closest('button'); if (!b) return; if (b.dataset.l) speak(b.dataset.l, 'bar'); else { scrollTo({ top: 0, behavior: S.still || scrollY > innerHeight * 3 ? 'instant' : 'smooth' }); $('.rail nav a').focus({ preventScroll: true }); } };

  const here = $('.here'), links = $$('.rail nav a'), spy = () => { let k = 0; IDS.forEach((id, i) => { if ($('#' + id).getBoundingClientRect().top < innerHeight * 0.4) k = i; }); links.forEach((a, i) => a.classList.toggle('on', i === k)); here.style.transform = `translateY(${links[k].offsetTop}px)`; };
  $('.rail nav').onclick = (e) => { const a = e.target.closest('a'); if (a) { e.preventDefault(); leap($(a.getAttribute('href'))); } }; addEventListener('scroll', spy, { passive: true }); addEventListener('resize', spy);

  // Windows 里关掉了动画：全部停住，写明为什么。开着页面时才关掉，也一样
  const calm = matchMedia('(prefers-reduced-motion: reduce)'), still = () => { $$('.still8').forEach((p) => put(p, S.still ? 'Windows 里关掉了动画，所以这里没有自己播放。点播放键可以看。' : '')); };
  calm.addEventListener('change', () => { S.still = calm.matches; if (S.still) { same.go(false); film.go(false); } still(); }); still();

  theme(q.get('t') === 'dark' ? 'dark' : 'light'); speak(S.T[q.get('l')] ? q.get('l') : 'zh', q.get('l') ? 'bar' : 'film'); spy();
  // FACTS 里有两样能从文字表当场数出来：条数和最长的提示。文字重新生成以后对不上，就在控制台里列出来
  const stale = () => { const count = (o) => (o && typeof o === 'object' ? Object.values(o).reduce((n, x) => n + count(x), 0) : 1), out = []; L8.forEach((l) => { const J = window.L10N[l], n = count(J), t = Math.max(...Object.values(J.line).map((x) => ('Studio Display XDR' + J.sep + x.replace('{hz}', '120').replace('{pic}', '5120 × 2880')).length)); if (n !== FACTS.texts) out.push(`${l} 文字 ${FACTS.texts} → ${n}`); if (t !== FACTS.tip[l]) out.push(`${l} 提示 ${FACTS.tip[l]} → ${t}`); }); return out; };
  if (stale().length) console.warn('langs.js 里的 FACTS 要更新：' + stale().join('；'));
  // 检查用的把手，steps 里的 langs-chk*.json 靠它走完全部状态
  window.LANGS = { FACTS, stale, same, film, sheet, words, get desk() { return D; }, speak, theme };
})();
