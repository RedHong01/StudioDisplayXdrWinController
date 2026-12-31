// 原型页的展示部分：两种语言并排、怎么回去、现在会卡住的地方、全部状态。都从状态机里取，不另写界面。
(() => {
  const S = window.SDM, H = S.html;

  // 从桌面出发，把几步依次走完，得到那一处的状态
  S.reach = (steps, { next = 'one', lang = 'zh' } = {}) => {
    let a = { ...S.app0, lang, next };
    steps.forEach((d) => { a = typeof d === 'object' ? { ...a, ...d } : S.step(a, d === 'lang:other' ? 'lang:' + Object.keys(S.T).find((l) => l !== a.lang) : d); });
    return a;
  };
  const GO = ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes'], END = [...GO, 'on:run'], LOW = ['world:low', ...GO.slice(1), 'on:run'];
  // 每种状态怎么走到：[步骤, 结局]
  const AT = {
    ok: [['icon']], row: [['icon', 'row:hdr']], lost: [['world:lost', 'icon']], ask: [['world:lost', 'icon', 'ask:repair']], denied: [['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:no']], run: [GO], stuck: [[...GO, 'world:stuck']], ending: [[...GO, 'world:stuck', 'win:stop', 'stop:go']], halt: [[...GO, 'win:stop', 'stop:go', 'on:end']], done: [END],
    replug: [END, 'replug'], replugUsb: [END, 'reboot'], reboot: [[...GO, { tried: ['replug'] }, 'on:run'], 'reboot'], turnon: [END, 'turnon'], limit: [[...END, { tried: ['repair'], res: 'limit' }], 'failed'], gone: [END, 'gone'], brokenBoot: [[{ auto: false }, ...GO, 'world:reboot', { next: 'failed' }, 'on:boot']], lid: [END, 'lid'], multi: [END, 'multi'], failed: [END, 'failed'], broken: [END, 'broken'],
    reboot2: [[...END, { tried: ['replug'], res: 'reboot' }], 'replug'], replug3: [[...END, { tried: ['repair'], res: 'replug' }], 'failed'], failed2: [[...END, { tried: ['reboot', 'replug'], res: 'failed' }], 'replug'], failed3: [[...LOW, { tried: ['reboot', 'replug'], res: 'failed' }], 'no5k'], failedLum: [['world:hdroff', 'world:nolum', ...GO.slice(1), 'on:run', { tried: ['reboot', 'replug'], res: 'failed' }], 'reboot'], noLumOff: [['world:hdroff', 'world:nolum', ...GO.slice(1), { run: 'dim' }, 'on:run']], cut: [[...GO, { step: 1 }, 'world:out']], cut2: [['world:perm', ...GO, { step: 1 }, 'world:out']],
    wait3: [[...END, 'world:out'], 'replug'], back3: [[...END, 'world:out', 'on:gone'], 'replug'], quick: [[...END, 'world:out', 'world:in'], 'replug'], other: [['world:other', 'icon']], unread: [['world:wake', 'on:checkbad', 'icon']], hdrbad: [['world:hdroff', 'icon', 'row:hdr', 'hdr', 'on:hdrbad']], doneOff: [['world:hdroff', ...LOW]], lost2: [[...END, 'world:lost']], away: [[...END, 'world:out']], stuckQuit: [[...GO, 'world:stuck', 'icon', 'ask:quit']],
    dark: [['world:dark', 'icon']], darkNow: [['world:dark', 'icon', 'only:go']], darkBad: [['world:dark', 'icon', 'only:go', 'on:onlybad']], mode: [['world:mode', 'icon']], calmLum: [['world:hdroff', 'world:nolum', ...GO.slice(1), 'on:run', { tried: ['reboot', 'replug'], res: 'failed' }, 'accept', 'icon', 'row:keys'], 'reboot'], keysOff: [['icon', 'keys', 'row:keys', 'row:keys']], undo: [GO, 'failed'],
    calm: [[...END, 'accept'], 'replug'], missing: [['world:lost', 'icon', 'ask:repair', { miss: 'gone' }]], softing: [['world:low', ...GO.slice(1), 'win:soft', 'soft:go']], recheck: [[...END, 'world:out', 'on:gone', 'world:in'], 'replug'], look: [['world:wake']], finding: [['world:out', 'icon', 'find']], nofind: [['world:out', 'icon', 'find', 'on:find']], keysBad: [['world:dead', 'icon', 'keys:start', 'on:keysbad']], calmLow: [['world:low', 'icon', 'accept']], keying: [['world:dead', 'icon', 'keys:start']], moving: [['world:both', 'icon', 'only:go']], no5k: [LOW, 'no5k'], half: [['world:half', 'icon']], both: [['world:both', 'icon']], bothBad: [['world:both', 'icon', 'only:go', 'on:onlybad']], low: [['world:low', 'icon']], soft: [['world:low', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'win:soft', 'soft:go', 'on:end', 'icon']], softBad: [['world:low', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'win:soft', 'soft:go', 'on:endbad', 'icon']], use2: [['world:both', 'icon', 'only:both']], lapBad: [[{ lapBad: true }, 'icon']], hdroff: [['world:hdroff', 'icon', 'row:hdr']], nolum: [['world:hdroff', 'world:nolum', 'icon']],
    stopped: [['world:dead', 'icon']], perm: [['world:perm', 'icon', 'row:pc']], out: [['world:out', 'icon']], boot: [[{ busy: 'boot' }, 'icon']], quit: [['icon', 'ask:quit']]
  };
  S.AT = AT;
  const LIVE = { undo: ['failed', 20600], run: ['one', 6900], stuck: ['one', 5200], ending: ['one', 5200], softing: ['one', 5200], stuckQuit: ['one', 5200] };
  const state = (k, lang) => { const [s, next] = AT[k]; return { ...S.reach(s, { next, lang }), panel: true, menu: 0 }; }, live = (k, lang) => LIVE[k] && S.speak(lang, () => S.at(...LIVE[k], S.how(state(k, lang))));

  /* ---------- 两种语言并排：同一个时刻，一起往下走 ---------- */
  S.duo = (host) => {
    const SC = [['ok', 2600], ['run', 0], ['done', 2600], ['lost', 3000], ['replug', 3600], ['reboot', 3600], ['lid', 3600], ['failed', 3600], ['turnon', 3600], ['gone', 3600], ['dark', 3000], ['out', 3000], ['stopped', 3000]], langs = Object.keys(S.T), st = { i: 0, x: 0, on: !S.still, seen: false, last: 0, id: 0, lang: 'zh' };
    const el = H(`<div class="pl"><div class="seg duo-pick" role="group">${SC.map(([k]) => `<button data-k="${k}"></button>`).join('')}</div><div class="duo"><div class="w0"></div><div class="w1"></div><div class="w2"></div></div>
      <div class="pl-bar"><button class="pl-go"><svg viewBox="0 0 16 16" aria-hidden="true"><path class="p1" fill="currentColor" d="M3 2h4v12H3zM9 2h4v12H9z"/><path class="p2" fill="currentColor" d="M3 1l11 7-11 7z"/></svg></button></div></div>`);
    host.replaceChildren(el); const $ = (q) => el.querySelector(q), P = {}, R = {};
    langs.forEach((l) => { P[l] = S.panelView(() => {}); R[l] = S.repairView(() => {}); $('.w0').append(P[l].el); $('.w1').append(R[l].el); const m = S.menuModel({ ...S.app0, lang: l, menu: 1 })[0], v = S.menuView(() => {}); v.set(m, l); $('.w2').append(v.el); [P[l].el, R[l].el, v.el].forEach((e) => { e.inert = true; }); });
    const show = () => {
      const [k] = SC[st.i], run = k === 'run';
      langs.forEach((l) => { const a = state(k, l), m = run ? S.speak(l, () => S.at('one', Math.min(st.x, S.runs.one.len - 1), S.how(a))) : null; P[l].set(S.panelModel(a, m)); if (run || S.ends[a.res] || k === 'done') R[l].set(S.winModel({ ...a, win: true }, m)); });
      el.querySelectorAll('.duo-pick button').forEach((b, i) => b.setAttribute('aria-pressed', i === st.i));
    };
    const pick = (i) => { st.i = i; st.x = 0; show(); };
    const tick = () => { cancelAnimationFrame(st.id); st.last = 0; if (st.on && st.seen && !document.hidden) st.id = requestAnimationFrame(frame); };
    const frame = (t) => { if (!st.on || !st.seen || document.hidden) return; st.x += st.last ? Math.min(80, t - st.last) / S.slow : 0; st.last = t; const [k, ms] = SC[st.i]; if (st.x >= (ms || S.runs.one.len)) pick((st.i + 1) % SC.length); else if (k === 'run') show(); st.id = requestAnimationFrame(frame); };
    const go = (on) => { st.on = on; el.classList.toggle('off', !on); const W = S.P[st.lang].pl; $('.pl-go').setAttribute('aria-label', on ? W.pause : W.play); tick(); };
    $('.pl-go').onclick = () => go(!st.on); $('.duo-pick').onclick = (e) => { const b = e.target.closest('button'); if (b) pick([...b.parentNode.children].indexOf(b)); };
    const speak = (l) => { st.lang = l; el.querySelectorAll('.duo-pick button').forEach((b) => { b.textContent = S.P[l].state[b.dataset.k]; }); $('.duo-pick').setAttribute('aria-label', S.P[l].pl.group); go(st.on); };
    new IntersectionObserver((l) => { st.seen = l[l.length - 1].isIntersecting; tick(); }, { threshold: 0.1 }).observe(el); document.addEventListener('visibilitychange', tick);
    // 两个修复窗口缩到能并排放下；放不下就上下排，用原来的大小
    new ResizeObserver(() => { const w = $('.duo').clientWidth - 56, z = (w - 32) / 2 / 680; $('.w1').style.setProperty('--z', z >= 0.7 ? Math.min(1, Math.floor(z * 100) / 100) : 1); }).observe(el);
    S.cut(el, () => { st.i = SC.findIndex(([k]) => k === 'replug'); show(); st.i = 1; st.x = 6900; show(); st.i = 0; st.x = 0; show(); }); speak('zh'); return { pick, go, speak, st };
  };

  /* ---------- 怎么回去 ---------- */
  S.waysView = (host, jump) => {
    let on = -1;
    const draw = (l) => {
      const T = S.P[l].tree, more = (i, L) => { for (let j = i + 1; j < T.length; j++) { if (T[j][0] <= L) return false; if (T[j][0] === L + 1) return true; } return false; };
      host.innerHTML = `<div class="ways">${T.map(([k, name, back], i) => { const v = []; for (let L = 0; L < k - 1; L++) if (more(i, L)) v.push(`<i class="v" style="--l:${L}"></i>`); if (k) v.push(`<i class="v ${more(i, k - 1) ? '' : 'last'}" style="--l:${k - 1}"></i><i class="h"></i>`); if (T[i + 1] && T[i + 1][0] > k) v.push(`<i class="v" style="--l:${k};top:19px"></i>`); return `<button data-i="${i}" class="${k ? '' : 'root'} ${i === on ? 'on' : ''}" style="--k:${k}">${v.join('')}<i class="q"></i><span><u>${name}</u></span><em>${back}</em></button>`; }).join('')}</div>`;
    };
    host.onclick = (e) => { const b = e.target.closest('button'); if (!b) return; on = +b.dataset.i; host.querySelectorAll('button').forEach((x, i) => x.classList.toggle('on', i === on)); const r = S.P.zh.tree[on]; jump(r[3], r[4]); };
    return { draw };
  };
  // 现场走一遍：每帧只用几毫秒，不挡别的
  S.walkView = (host) => {
    let g = null, res = null, lang = 'zh', id = 0, seen = false, started = false; const n = (x) => x.toLocaleString('en-US');
    const draw = (r) => {
      const W = S.P[lang].walk, d = r && r.done, bad = r ? r.bad.reduce((a, b) => a + b, 0) : 0;
      if (host.dataset.l !== lang) { host.dataset.l = lang; host.innerHTML = `<div class="walk"><div><h3>${W.h}</h3><div class="big"></div><p class="now"></p><p class="mut">${W.full(n(S.walked))}</p><button class="lnk"></button></div><ol>${W.ok.map(() => '<li></li>').join('')}</ol></div>`; host.querySelector('button').onclick = start; }
      host.querySelector('.big').textContent = r ? n(r.moves) : '0'; host.querySelector('.now').textContent = W.p({ states: r ? n(r.states) : 0, moves: r ? n(r.moves) : 0 }) + (d && bad ? W.bad(bad) : ''); host.querySelector('button').textContent = r && !d ? W.going : W.go; host.querySelector('button').disabled = !!(r && !d);
      host.querySelectorAll('li').forEach((li, i) => { const t = typeof W.ok[i] === 'function' ? W.ok[i]({ esc: r ? r.esc : 0 }) : W.ok[i]; if (li.textContent !== t) li.textContent = t; li.className = !r ? '' : r.bad[i] ? 'bad' : d ? 'ok' : ''; });
    };
    const frame = () => { if (!g || !seen || document.hidden) return; const t = performance.now(); let s; do s = g.next(); while (!s.done && performance.now() - t < 9); res = s.value; draw(res); if (s.done) g = null; else id = requestAnimationFrame(frame); };
    const start = () => { started = true; g = S.walk({ chunk: 60, most: 1 }); cancelAnimationFrame(id); id = requestAnimationFrame(frame); };
    new IntersectionObserver((l) => { seen = l[l.length - 1].isIntersecting; if (!seen) return; if (!started) start(); else { cancelAnimationFrame(id); id = requestAnimationFrame(frame); } }, { threshold: 0.3 }).observe(host);
    return { draw: (l) => { lang = l; draw(res); }, get result() { return res; } };
  };
  S.stuckView = (host, l) => { const P = S.P[l], n = (v) => P.dead.filter((r) => r[3] === v).length, tag = (v) => (v ? `<small${v === 2 ? ' class="ok"' : ''}>${P.stuck[3][v]}</small>` : '');
    host.innerHTML = `<table class="tb"><thead><tr>${P.stuck[2].map((t) => `<th scope="col">${t}</th>`).join('')}</tr></thead><tbody>${P.dead.map((r) => `<tr>${r.slice(0, 3).map((t, i) => `<td>${t}${i ? '' : tag(r[3])}</td>`).join('')}</tr>`).join('')}</tbody></table><p class="tb-sum">${P.stuck[4](P.dead.length, n(1), n(2))}</p>`; };

  /* ---------- 全部状态 ---------- */
  S.sheetView = (host) => {
    const PANELS = ['ok', 'row', 'run', 'lost', 'low', 'replug', 'wait3', 'back3', 'quick', 'replugUsb', 'reboot', 'reboot2', 'replug3', 'failed', 'failed2', 'failed3', 'failedLum', 'no5k', 'turnon', 'limit', 'broken', 'brokenBoot', 'gone', 'undo', 'lid', 'multi', 'stuck', 'ending', 'softing', 'soft', 'softBad', 'calm', 'calmLow', 'calmLum', 'mode', 'stopped', 'keying', 'keysBad', 'keysOff', 'both', 'use2', 'moving', 'bothBad', 'dark', 'darkNow', 'darkBad', 'lapBad', 'hdroff', 'hdrbad', 'nolum', 'perm', 'unread', 'other', 'out', 'finding', 'nofind', 'half', 'cut', 'cut2', 'boot', 'ask', 'denied', 'missing', 'quit', 'stuckQuit'], WINS = ['run', 'done', 'doneOff', 'noLum', 'noLumOff', 'replug', 'replugUsb', 'wait3', 'back3', 'recheck', 'reboot', 'lid', 'multi', 'failed', 'failed2', 'no5k', 'failed3', 'failedLum', 'turnon', 'limit', 'broken', 'brokenBoot', 'gone', 'dark', 'mode', 'stuck', 'ending', 'softing', 'soft', 'softBad', 'halt', 'cut', 'away', 'half', 'look', 'unread', 'lost2', 'low', 'other', 'ask', 'stop', 'askSoft'], ICONS = ['ok', 'act', 'fail', 'calm', 'off'], NOTES = ['auto', 'done', 'doneOff', 'noLum', 'noLumOff', 'replug', 'reboot', 'lid', 'multi', 'failed', 'no5k', 'turnon', 'limit', 'broken', 'gone', 'stuck', 'back', 'backOff', 'soft', 'softBad', 'halt', 'first'], HUDS = { hudSdr: ['sdr', 65], hudBack: ['back', 40], hudMax: ['sdr', 100], hudBad: ['bad', null] };
    host.innerHTML = '<h3></h3><div class="sheet"></div>'.repeat(6); host.children[3].classList.add('two'); S.PANELS = PANELS; S.WINS = WINS; const box = host.querySelectorAll('.sheet'), hs = host.querySelectorAll('h3'), all = [];
    const add = (i, el, cap, f) => { el.inert = true; const g = H('<figure><figcaption></figcaption></figure>'); g.append(el); box[i].append(g); all.push((l) => { g.firstChild.textContent = cap(l); f(l); }); };
    PANELS.forEach((k) => { const v = S.panelView(() => {}); add(0, v.el, (l) => S.P[l].state[k], (l) => S.cut(v.el, () => v.set(S.panelModel(state(k, l), live(k, l))))); });
    WINS.forEach((k) => { const v = S.repairView(() => {}), q = k === 'ask' ? ['failed', 'repair'] : k === 'stop' ? ['stuck', 'stop'] : k === 'askSoft' ? ['softing', 'soft', { ending: '' }] : [k, '']; add(1, v.el, (l) => (k === 'ask' ? S.P[l].state.ask : k === 'stop' ? S.T[l].ask.stop[0] : k === 'askSoft' ? S.T[l].ask.soft[0] : S.P[l].state[k]), (l) => S.cut(v.el, () => v.set(k === 'noLum' ? S.speak(l, () => S.finish('one', { end: 'done', text: 'noLum' })) : S.winModel({ ...state(q[0], l), ...q[2], panel: false, win: true, ask: q[1], at: q[1] ? 'win' : 'panel' }, live(q[0], l))))); });
    [0, 1].forEach((i) => { const v = S.menuView(() => {}); add(2, v.el, (l) => (i ? S.T[l].menu.more : S.P[l].groups[2]), (l) => v.set(S.menuModel({ ...S.app0, lang: l, menu: 2 })[i], l)); });
    ICONS.forEach((k) => { const e = H(`<div class="ics">${S.icon(k)}${S.icon(k)}</div>`); add(3, e, (l) => S.P[l].state[k === 'calm' ? 'calmI' : k], () => {}); }); [10, 40, 60, 90].forEach((p) => { const e = H(`<div class="ics">${S.icon('run', p)}${S.icon('run', p)}</div>`); add(3, e, (l) => `${S.P[l].state.run} ${p}%`, () => {}); });
    NOTES.forEach((k) => { const e = H('<div class="nt"><b></b><span></span></div>'); add(4, e, (l) => (k === 'auto' ? S.T[l].sw.auto : S.P[l].state[k]), (l) => { const n = S.T[l].note[k]; e.firstChild.textContent = n[0]; e.lastChild.textContent = n[1]; }); });
    Object.entries(HUDS).forEach(([k, [kind, value]]) => { const v = S.hudView(); add(5, v.el, (l) => S.P[l].state[k], (l) => { const L = S.T[l]; v.set({ lang: l, name: L.bright.ext, label: kind === 'bad' ? L.hud.bad : L.bright[kind], value, bad: kind === 'bad' }); }); });
    return { draw: (l) => { hs.forEach((h, i) => { h.textContent = S.P[l].groups[i]; }); all.forEach((f) => f(l)); } };
  };
})();
