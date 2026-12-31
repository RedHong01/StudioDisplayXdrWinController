// 可以操作的桌面：把状态机、三个视图和 Windows 的示意窗口接在一起。
(() => {
  const S = window.SDM, H = S.html;
  const X = '<svg viewBox="0 0 10 10" stroke="currentColor" fill="none" aria-hidden="true"><path d="M0 0l10 10M10 0L0 10"/></svg>';

  S.desktop = (host, { onChange } = {}) => {
    const el = H(`<div><div class="dt" tabindex="-1">
      <div class="at win" hidden></div><div class="at ext" hidden></div><div class="at panel" hidden></div><div class="at menu" hidden></div><div class="at note" hidden></div><div class="at start" hidden></div><div class="at hud" hidden></div><div class="at osd" hidden></div>
      <div class="uac" hidden></div><div class="blackout" hidden><span></span></div>
      <div class="task"><div><button data-do="start:menu" class="st"></button></div><div><span class="ph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor"><path d="M4 10l4-4 4 4"/></svg></span><button class="me" data-do="icon"></button><span class="ph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor"><path d="M2 6.500c3.500-3 8.500-3 12 0M4.500 9c2-1.700 5-1.700 7 0"/><circle cx="8" cy="11.500" r=".8" fill="currentColor"/></svg></span><span class="ph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor"><path d="M2.500 6.500v3h2l3 2.500V4l-3 2.500zM10.500 6c1 1 1 3 0 4"/></svg></span><span class="ck">14:02<br>2026/12/30</span></div></div>
    </div><div class="hint" role="status"><b></b><span></span><button class="lnk" data-do="reset"></button></div></div>`);
    host.replaceChildren(el);
    const $ = (q) => el.querySelector(q), dt = $('.dt'), slot = (n) => $('.at.' + n), me = $('.me'), text = (e, t) => { if (e.textContent !== t) e.textContent = t; };
    let a = { ...S.app0 }, x = 0, last = 0, raf = 0; const timers = {};
    const go = (d) => dispatch(d);
    const V = { panel: S.panelView(go), menu: S.menuView(go), sub: S.menuView(go), win: S.repairView(go), hud: S.hudView() };
    slot('panel').append(V.panel.el); slot('menu').append(V.menu.el, V.sub.el); slot('win').append(V.win.el); slot('hud').append(V.hud.el);
    slot('osd').append(H('<div class="sysw"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor" aria-hidden="true"><circle cx="8" cy="8" r="2.800"/><path d="M8 1v2M8 13v2M1 8h2M13 8h2M3 3l1.500 1.500M11.500 11.500L13 13M13 3l-1.500 1.500M4.500 11.500L3 13"/></svg><i><b></b></i><span></span></div>'));

    const show = (box, v) => { box.token = 0; box.hidden = false; box.inert = false; v && v.el.getAnimations().forEach((n) => n.cancel()); };
    const hide = (box, v) => { const t = (box.token = Math.random()); box.inert = true; /* 正在收起的一层不再接点击 */ (v ? v.close() : Promise.resolve()).then(() => { if (box.token === t) { box.hidden = true; v && v.el.getAnimations().forEach((n) => n.cancel()); } }); };
    const live = () => (a.run && !a.other ? S.speak(a.lang, () => S.at(a.run, Math.min(x, S.runs[a.run].len - 1), S.how(a))) : null);

    const dispatch = (d) => {
      const was = a, f = document.activeElement, inside = dt.contains(f), key = f && f.dataset ? f.dataset.do || f.dataset.was : '', box = f && f.closest('.dt .shell');
      if (d === 'reset') { a = { ...S.app0, lang: a.lang, follow: a.follow, next: a.next }; x = 0; S.setLevel('sdr', 62); S.setLevel('back', 45); S.setLevel('lap', 70); }
      else if (['world:out', 'stop:go', 'soft:go', 'quit:stop'].includes(d) && live()) a = S.step({ ...a, step: Math.max(0, live().step) }, d); else a = S.step(a, d);
      if (a.ask && (a.ask !== was.ask || a.miss !== was.miss)) asked = performance.now();
      sync(was); focus(was, d, inside, key); if (inside) steady(box, key); onChange && onChange(a, d);
    };
    // 亮度键。内屏亮着（没接外屏也算）：只有 Windows 管，调内屏。只亮外屏：调外屏，每按一次 5%，弹我们的提示；内屏保持自己的数。
    // Windows 自己的提示两种时候都会弹，写的永远是内屏。面板开着时数字就在面板里，不再弹我们的提示
    const keyed2 = () => !a.both && a.cable === 'in' && a.app === 'on' && a.keys === 'on' && !a.run && !['boot', 'check'].includes(a.busy); // 亮度键这时归外屏
    const flash = (n, v) => { const b = slot(n), was = b.hidden || b.inert; show(b, v); if (was) v ? v.open() : S.play(b, [{ opacity: 0 }, { opacity: 1 }], 120); clearTimeout(timers[n]); timers[n] = setTimeout(() => { delete timers[n]; hide(b, v); if (!timers.hud && !timers.osd) where(); }, 1500); };
    const press = (d) => {
      if (a.uac || a.busy === 'restart') return; const L = S.T[a.lang], lit = a.both || a.cable !== 'in', ours = keyed2(), ok = a.hdr === 'on' || a.lum, stays = lit || a.app !== 'on' || a.keys !== 'on';
      const seen = Math.max(0, Math.min(100, S.level.lap + d * 10)); if (stays) S.setLevel('lap', seen); // Windows 一次改 10。只亮外屏时，我们的程序随后把内屏放回原来的数；程序没开或亮度键关掉了，就没有人放回去
      const o = slot('osd'); o.querySelector('b').style.width = seen + '%'; o.querySelector('span').textContent = seen; flash('osd');
      if (ours) { const k = a.hdr === 'on' ? 'sdr' : 'back', from = S.level[k]; if (ok) S.setLevel(k, from + d * 5); if (!a.panel) { V.hud.set({ lang: a.lang, name: L.bright.ext, label: ok ? (a.hdr === 'on' ? L.bright.sdr : L.bright.back) : L.hud.bad, value: ok ? S.level[k] : null, bad: !ok }); flash('hud', V.hud); if (ok && S.level[k] === from) V.hud.nudge(d); } }
      const [w, t] = S.P[a.lang].where[lit ? 'keyLap' : ours ? (ok ? 'keyExt' : 'keyBad') : 'keyNone']; text($('.hint b'), w); text($('.hint span'), t);
    };
    const where = () => { const [w, t] = S.where(a); text($('.hint b'), w); text($('.hint span'), t); };
    // 看得见、点得到：收起的行、收起的提问和正在关的一层都不算
    const live1 = (e) => { const n = e.closest('.c-more'), k = e.closest('.c-foot .ask'); return e.tabIndex >= 0 && !e.closest('[hidden], [inert]') && (!n || n.parentNode.matches('.open, .cur, .end3')) && (!k || k.parentNode.matches('.asking')) && !(e.closest('.c-foot .links') && e.closest('.asking')); };
    const pick = (root, sel) => [...root.querySelectorAll(sel)].find(live1);
    const LIKE = { 'only:go': 'only', 'only:both': 'only', 'hdr:on': 'hdr' }, same = (box, key) => key && (pick(box, `[data-do="${key}"], [data-was="${key}"]`) || (LIKE[key] && pick(box, `[data-do="${LIKE[key]}"]`)));
    // 内容自己变了，正用着的按钮被换掉：停在同名的按钮上，没有就停在这一层，再没有就回到图标。绝不跳到别的按钮上，不然再按一下就点错了
    const steady = (box, key) => {
      const now = document.activeElement; if (dt.contains(now) && now !== dt && !now.closest('[hidden], [inert]') && (now === me || now.closest('.menu, .sysw, .task') || now.matches('.shell') || live1(now))) return;
      const t = box && !box.closest('[hidden], [inert]') ? same(box, key) || box : a.menu ? V.menu.el.querySelector('button') : a.app === 'on' ? me : $('.st'); t.focus(quiet());
    };
    // 直接跳到某一处：把那几步依次走完，再整个摆出来
    const jump = (steps, next) => {
      const was = a; a = S.reach(steps, { next: next || 'one', lang: a.lang });
      if (a.busy === 'boot') a = S.step(a, 'on:boot'); x = 0; if (a.stuck || a.ending) x = S.runs[a.run].beats[3].from + 1400;
      sync({ ...was, panel: false, menu: 0, win: false, run: '', ext: '', note: '', start: false }); onChange && onChange(a, 'jump');
    };
    const sync = (was) => {
      const P = S.P[a.lang], Y = P.sys;
      if (a.run && a.run !== was.run) { if (!a.stuck && !a.ending) x = 0; last = 0; cancelAnimationFrame(raf); raf = requestAnimationFrame(frame); }
      const m = live();
      if (a.panel) { const fresh = !was.panel; if (fresh) { show(slot('panel'), V.panel); S.cut(V.panel.el, () => V.panel.set(S.panelModel(a, m))); V.panel.open(); } else V.panel.set(S.panelModel(a, m)); } else if (!slot('panel').hidden) hide(slot('panel'), V.panel);
      if (a.menu) { const [i, j] = S.menuModel(a); V.menu.set(i, a.lang); if (j) V.sub.set(j, a.lang); if (!was.menu) { show(slot('menu'), V.menu); V.menu.open(); } V.sub.el.hidden = !j; if (j && was.menu !== 2) V.sub.open(); } else if (!slot('menu').hidden) hide(slot('menu'), V.menu);
      if (a.win) { const w = S.winModel(a, m); if (!was.win) { show(slot('win'), V.win); S.cut(V.win.el, () => V.win.set(w)); V.win.open(); } else V.win.set(w); } else if (!slot('win').hidden) hide(slot('win'), V.win);
      dt.dataset.l = a.lang; dt.lang = S.T[a.lang].tag; const tag = a.lang + a.ext + a.note + a.start + a.uac;
      if (el.dataset.tag !== tag) {
        el.dataset.tag = tag;
        const e = Y[a.ext], b = slot('ext'); if (e) b.replaceChildren(H(`<div class="sysw" role="dialog" aria-label="${e[0]}"><header><span>${e[0]}${Y.hint}</span><button data-do="ext:close" aria-label="${Y.close}">${X}</button></header><div class="in3"><b>${e[1]}</b>${e[2]}</div></div>`)); b.hidden = !e;
        const n = S.T[a.lang].note[a.note], c = slot('note'); if (n) { c.replaceChildren(H(`<div class="sysw"><button class="go" data-do="note:open"><b>${n[0]}</b>${n[1]}</button><button class="x" data-do="note:close" aria-label="${Y.noteClose}">${X}</button></div>`)); if (a.note !== was.note) S.play(c, [{ transform: 'translateX(40px)', opacity: 0 }, { transform: 'none', opacity: 1 }], 240); } c.hidden = !n;
        const s = slot('start'); if (a.start) s.replaceChildren(H(`<div class="sysw" role="menu"><p>${Y.startMenu}${Y.hint}</p><button role="menuitem" data-do="start">${S.icon('ok')}<span>Studio Display</span></button></div>`)); s.hidden = !a.start;
        const u = Y.uac[a.uac]; if (u) $('.uac').replaceChildren(H(`<div class="sysw" role="alertdialog" aria-label="${u[0]}"><header><span>${u[0]}${Y.hint}</span></header><div class="in3"><b>${u[1]}</b>${u[2]}<div class="b2"><button data-do="uac:yes">${Y.yes}</button><button data-do="uac:no">${Y.no}</button></div></div></div>`)); $('.uac').hidden = !u;
      }
      text($('.st'), Y.start); text($('.hint button'), Y.reset); dark(m); icon(m);
      // 面板打开、开始修复、外屏不在了、程序退出：亮度提示马上收起
      where(); if (a.panel || a.uac || a.busy === 'restart' || !keyed2()) { clearTimeout(timers.hud); delete timers.hud; slot('hud').hidden = true; }
      const T = { only: 1600, boot: 1800, check: 1800, restart: 2200, keys: 1400, lum: 1200, hdr: 1200, find: 2600, bye: 3200 };
      for (const k in T) if (a.busy === k && !timers[k]) timers[k] = setTimeout(() => { delete timers[k]; dispatch('on:' + k); }, T[k]); else if (a.busy !== k && timers[k]) { clearTimeout(timers[k]); delete timers[k]; }
      if (a.ending && !timers.end) timers.end = setTimeout(() => { delete timers.end; dispatch('on:end'); }, 2800); else if (!a.ending && timers.end) { clearTimeout(timers.end); delete timers.end; }
      // 线拔下来满 3 秒才算数；停住的修复到时候自己停下（真实是十分钟，这里 30 秒）
      [['gone', S.soon(a).includes('on:gone'), 3000], ['hang', !!a.run && a.stuck, 30000]].forEach(([k, on, ms]) => { if (on && !timers[k]) timers[k] = setTimeout(() => { delete timers[k]; dispatch('on:' + k); }, ms); else if (!on && timers[k]) { clearTimeout(timers[k]); delete timers[k]; } });
      if (a.note !== was.note || !a.note) { clearTimeout(timers.note); if (a.note) timers.note = setTimeout(() => dispatch('on:note'), 9000); }
    };
    // 黑屏只在这一步里出现；重启时整个桌面都黑
    const dark = (m) => { const Y = S.P[a.lang].sys, r = a.busy === 'restart', on = r || (m && m.black && !a.stuck && !a.ending); $('.blackout').hidden = !on; if (on) text($('.blackout span'), r ? Y.restart : Y.black); };
    let pic = '';
    const icon = (m) => {
      const k = S.kind(a), id = S.iconKey(a, k), q = m && !a.ending ? Math.floor(m.pct / 25) : 0, L = S.T[a.lang], w = S.wordKey(a, k);
      me.hidden = a.app === 'off'; me.classList.toggle('on', a.panel || !!a.menu); if (pic !== id + q) { pic = id + q; me.innerHTML = S.icon(id, m && !a.ending ? m.pct : 0); }
      // 提示和读屏念的名字：修的时候是"正在修复 34%"，平时是一句完整的话
      const tip = 'Studio Display XDR' + L.sep + (m && w === 'run' ? `${L.word.run} ${Math.round(m.pct)}${S.X[a.lang].unit}` : k === 'quit' ? '' : S.panelModel(a, m).line); if (me.title !== tip) { me.title = tip; me.setAttribute('aria-label', tip); }
    };
    // 焦点：打开一层就进去，关掉一层就回到打开它的地方。要确认时先停在"不做"上
    // 焦点框：刚才用的是键盘就画，用的是鼠标就不画
    let keyed = false, asked = 0; const quiet = () => ({ focusVisible: keyed, preventScroll: true });
    document.addEventListener('keydown', () => { keyed = true; }, true); document.addEventListener('pointerdown', () => { keyed = false; }, true);
    const focus = (was, d, inside, key) => {
      if (d.startsWith('on:') || d.startsWith('world') || (!inside && !['icon', 'icon:menu'].includes(d))) return; const q = (s) => pick(V.panel.el, s), first = () => q('.ask .lnk') || q('.c-body .btn') || (S.panelModel(a).bright.on ? V.panel.track : q('.links .lnk')) || V.panel.el;
      if (a.uac) return $('.uac [data-do="uac:no"]').focus(quiet()); if (a.start) return $('.at.start button').focus(quiet());
      if (a.menu === 2 && was.menu !== 2) return V.sub.focus(); if (a.menu && !was.menu) return V.menu.focus(); if (a.menu === 1 && was.menu === 2) return V.menu.el.querySelector('[data-do="menu:more"]').focus();
      if (a.menu) return;
      if (a.panel) {
        if (a.ask && (a.ask !== was.ask || a.miss !== was.miss)) return q('.ask .lnk')?.focus(quiet());
        if (!was.panel) return first().focus(quiet());
        // 刚才按的那个还在，就停在它上面；问题收起来，回到问它的那个按钮；行收起来，回到那一行；都没有就停在面板上
        const now = document.activeElement, row = was.row || S.openRow(was); if (!dt.contains(now) || !live1(now)) (same(V.panel.el, key) || (was.ask && !a.ask && q(`[data-do="ask:${was.ask}"]`)) || (row && q(`[data-do="row:${row}"]`)) || V.panel.el).focus(quiet());
        return;
      }
      if (a.ext && !was.ext) return $('.at.ext button').focus(quiet());
      if (a.win) { const w = V.win.el, no = w.querySelector('.go .lnk:last-child'); if (a.ask && (a.ask !== was.ask || a.miss !== was.miss)) return no && no.focus(quiet()); if (!was.win || !w.contains(document.activeElement)) return ((was.win && (same(w, key) || (was.ask && same(w, 'win:' + was.ask)))) || w).focus(quiet()); return; }
      if (a.ext) return $('.at.ext button').focus(quiet()); if (a.app === 'on') return me.focus(quiet()); $('.st').focus(quiet());
    };
    const frame = (t) => {
      if (!a.run) return; const step = last ? Math.min(80, t - last) : 0; last = t; const held = a.stuck || a.ending; if (!held) x += step / S.slow;
      if (x >= S.runs[a.run].len) { dispatch('on:run'); return; }
      if (!held && !a.other) { const m = live(), f = document.activeElement, box = f && f.closest('.dt .shell'), key = box && f.dataset.do; if (a.panel) V.panel.set(S.panelModel(a, m)); if (a.win) V.win.set(S.winModel(a, m)); dark(m); icon(m); if (box) steady(box, key); } raf = requestAnimationFrame(frame);
    };
    // "做"的按钮刚出现时不接鼠标：手快连点两下，不会一下子就重启。双击图标，也不会打开又关上
    let opened = 0; el.addEventListener('click', (e) => {
      if (!e.detail) return; const b = e.target.closest('button'), t = performance.now(); if (!b) return;
      const yes = b.matches('.btn') && b.closest('.c-foot .ask, .c-win.asking footer'), twice = b === me && t - opened < 500; if (b === me && !twice) opened = t;
      if (yes ? e.detail > 1 || t - asked < 700 : twice) { e.stopPropagation(); e.preventDefault(); }
    }, true);
    el.addEventListener('click', (e) => { const b = e.target.closest('[data-do]'); if (!b || e.composedPath().some((n) => n.classList && n.classList.contains('shell'))) return; dispatch(b.dataset.do); });
    me.addEventListener('contextmenu', (e) => { e.preventDefault(); dispatch('icon:menu'); });
    // 点面板、菜单以外的任何地方，都会把它们关掉
    dt.addEventListener('pointerdown', (e) => { if ((a.panel || a.menu || a.start) && !a.uac && !e.target.closest('.at.panel, .at.menu, .at.start, .task button, .uac')) dispatch('away'); });
    // 修复的时候按住空格 2 秒：只缺 HDR 就结束这次修复，连 5K60 也没有就换成兼容画面。焦点在哪都行，屏幕黑着也能用；短按还是原来的意思
    let hold = 0, held = false; const drop = () => { clearTimeout(hold); hold = 0; }, can = () => a.run && !a.other && !a.ending && (a.win || a.panel);
    dt.addEventListener('keyup', (e) => { if (e.key !== ' ') return; drop(); if (held) { held = false; e.preventDefault(); e.stopPropagation(); } }, true);
    dt.addEventListener('keydown', (e) => {
      if (e.key === ' ' && can() && !e.target.closest('.uac, .menu, .start, .ext')) { if (!hold && !e.repeat) hold = setTimeout(() => { hold = 0; if (can()) { held = true; dispatch(a.pic === 'ok' ? 'stop:go' : 'soft:go'); } }, 2000); if (e.target === V.win.el || e.target === V.panel.el) e.preventDefault(); if (e.repeat) { e.preventDefault(); return; } }
      // Tab 只在这一层里转圈，和真正的窗口一样。要离开就按 Esc
      const lay = e.key === 'Tab' && !e.altKey && !e.ctrlKey && e.target.closest('.uac, .at.panel, .at.win, .at.ext');
      if (lay) { const l = [...lay.querySelectorAll('button, [tabindex="0"]')].filter(live1), i = l.indexOf(e.target); if (!l.length) e.preventDefault(); else if (e.shiftKey ? i <= 0 : i === l.length - 1) { e.preventDefault(); l[e.shiftKey ? l.length - 1 : 0].focus(quiet()); } }
      if (e.key === 'Escape') { dispatch('esc'); e.preventDefault(); }
      else if ((e.key === 'ContextMenu' || (e.key === 'F10' && e.shiftKey)) && e.target === me) { dispatch('icon:menu'); e.preventDefault(); }
      else if (a.menu && e.key === 'ArrowRight' && e.target.dataset.do === 'menu:more' && a.menu === 1) dispatch('menu:more'); else if (a.menu === 2 && e.key === 'ArrowLeft') dispatch('menu:back');
    });
    sync({ ...a, app: '', start: false }); onChange && onChange(a, '');
    return { go: dispatch, jump, press, get state() { return a; }, set state(b) { const was = a; a = b; sync(was); onChange && onChange(a, 'set'); }, V, el, live };
  };
})();
