// 逐个摆出每一种面板、窗口、菜单、亮度提示，量有没有截断、碰在一起、太高。STATES 由 collect.js 收集
(() => {
  const S = window.SDM;
  const lines = (e) => { const r = document.createRange(); r.selectNodeContents(e); return new Set([...r.getClientRects()].filter((x) => x.width > 1).map((x) => Math.round(x.bottom / 6))).size; };
  const wide = (e) => { const r = document.createRange(); r.selectNodeContents(e); return r.getBoundingClientRect().width; };
  const cutX = (e) => e.scrollWidth > e.clientWidth + 0.5, vis = (e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0 && getComputedStyle(e).visibility !== 'hidden'; };
  // 每种语言的词在色带里有多长：面板最多 256，和四个汉字一样长，窗口 372
  S.words = (L) => {
    const host = S.html('<div style="position:absolute;left:0;top:0;width:1200px"></div>'); document.body.append(host); const out = {}, X = S.X[L];
    const pv = S.panelView(() => {}), wv = S.repairView(() => {}); host.append(pv.el, wv.el); S.cut(pv.el, () => pv.set(S.panelModel({ ...S.app0, lang: L, panel: true }))); S.cut(wv.el, () => wv.set(S.winModel({ ...S.app0, lang: L, win: true, last: 'one' })));
    const one = (v, w) => { const c = v.el.querySelector('.c-four'); if (X.band === 'turn') { const b = c.querySelector('b'); b.textContent = w; const r = document.createRange(); r.selectNodeContents(b); return Math.round(r.getBoundingClientRect().height); } return [...w].reduce((n, x) => n + (x === ' ' ? (v === pv ? 14 : 24) : v === pv ? 50 : 88), 0); };
    for (const w of new Set(Object.values(S.T[L].word))) out[w] = [one(pv, w), one(wv, w)]; host.remove(); return out;
  };
  S.measure = (L, D, part = 0, of = 1) => {
    const host = S.html('<div style="position:absolute;left:0;top:0;width:800px"></div>'); document.body.append(host); const bad = {}, note = (k, w) => { (bad[k] = bad[k] || new Map()).set(w, (bad[k].get(w) || 0) + 1); };
    const pv = S.panelView(() => {}), wv = S.repairView(() => {}), mv = S.menuView(() => {}), hv = S.hudView(); host.append(pv.el, wv.el, mv.el, hv.el);
    const seen = new Map(), W0 = S.words(L), T = S.T[L], tall = new Map(), kinds = {}; let max = 0, noteMax = 0, winMax = 0, footMin = 999, gapMin = 999, linkMin = 999, menuH = [0, 0], tip = 0, swMax = 0;
    const live = (v) => (v ? S.speak(L, () => S.at(v[0], v[1])) : null), mine = (l) => l.filter((x, i) => i % of === part);
    for (const [d, v] of mine(D.panels)) {
      const a = { ...S.app0, ...d, lang: L }, m = S.panelModel(a, live(v)), sig = JSON.stringify([m.rows.map((r) => [r.v, r.body, r.st === 'todo']), m.bright.label, m.bright.note, m.bright.act && m.bright.act.label, m.bright.on, m.inner.note, m.inner.known, m.links.map((x) => x.label), m.ask]);
      // 排出来一模一样的不再量，只核对色带上的字放不放得下
      if (seen.has(sig)) { const h0 = seen.get(sig); kinds[m.kind] = Math.max(kinds[m.kind] || 0, h0); if (h0 - 2 - 22 - 20 - 148 < W0[m.word][0]) note('色带的字碰到下面的名字', `${m.word}，面板高 ${h0}`); continue; }
      S.cut(pv.el, () => pv.set(m)); const el = pv.el, h = el.offsetHeight; max = Math.max(max, h); seen.set(sig, h); kinds[m.kind] = Math.max(kinds[m.kind] || 0, h);
      const open = el.querySelector('.c-node.open .c-body h3') || el.querySelector('.c-foot.asking h3') || el.querySelector('.c-node.open .c-body p'), t = open ? open.textContent : '', nt = el.querySelector('.c-note').textContent; if (h > 700) { const k = `${m.kind} | ${t} | ${nt}`; if (!tall.has(k) || tall.get(k) < h) tall.set(k, h); }
      el.querySelectorAll('.c-line .hd').forEach((x) => { const l = x.querySelector('.l'), w = x.querySelector('.v'); if (!w.textContent.trim()) { if (cutX(l)) note('行名截断', l.textContent); return; } const g = 254 - 12 - l.offsetWidth - wide(w); gapMin = Math.min(gapMin, x.clientWidth - 12 - l.offsetWidth - wide(w)); if (cutX(w) || cutX(l) || w.getBoundingClientRect().left + w.clientWidth - wide(w) < l.getBoundingClientRect().right + 6) note('行名和数值挤在一起', `${l.textContent} | ${w.textContent} 差 ${Math.round(l.offsetWidth + wide(w) + 12 - (x.clientWidth - 12))}`); });
      el.querySelectorAll('.c-body, .c-foot .ask section, .c-note').forEach((x) => { if (vis(x) && cutX(x)) note('正文太宽', x.textContent.slice(0, 60)); });
      const L1 = [...el.querySelectorAll('.links .lnk')]; if (vis(L1[0])) { const box = el.querySelector('.links'), free = box.clientWidth - 44 - L1.reduce((n, x) => n + x.offsetWidth, 0), g = L1.length > 1 ? free / (L1.length - 1) : free; linkMin = Math.min(linkMin, g); if (g < 12) note('底部入口太挤', L1.map((x) => x.textContent).join(' | ') + ` 间隔 ${Math.round(g)}`); }
      const cap = el.querySelector('.c-bright .cap2'), nm = cap.querySelector('.nm'), kd = cap.querySelector('.kd'), num = cap.querySelector('.num'); for (const x of [nm, kd]) if (wide(x) > num.getBoundingClientRect().left - x.getBoundingClientRect().left - 6) note('外屏那一块太挤', x.textContent + ' 多 ' + Math.round(wide(x) - (num.getBoundingClientRect().left - x.getBoundingClientRect().left - 6)));
      const lap = el.querySelector('.c-lap .cap2'), ln = lap.querySelector('.nm'), lk = lap.querySelector('.kd'), lu = lap.querySelector('.num'); if (lk.textContent && wide(ln) + 10 + wide(lk) + 10 + wide(lu) > lap.clientWidth) note('内屏那一行太挤', `${ln.textContent} | ${lk.textContent} | ${lu.textContent} 多 ${Math.round(wide(ln) + 20 + wide(lk) + wide(lu) - lap.clientWidth)}`);
      noteMax = Math.max(noteMax, lines(el.querySelector('.c-note')));
      el.querySelectorAll('.c-body .btn, .c-body .lnk, .c-foot .ask .btn, .c-foot .ask .lnk').forEach((b) => { if (!vis(b)) return; if (b.offsetWidth > b.closest('.c-body, section').clientWidth + 0.5) note('按钮太宽', b.textContent + ' ' + b.offsetWidth); if (lines(b) > 1) note('按钮折行', b.textContent); });
      el.querySelectorAll('.c-body .row').forEach((r) => { if (!vis(r)) return; const s = r.querySelector('span'), n = lines(s); swMax = Math.max(swMax, n); if (n > 2 || cutX(r)) note('开关那一行太长', `${s.textContent} ${n} 行`); });
      const w = el.querySelector('.c-four'), tail = el.querySelector('.c-tail').getBoundingClientRect(), wb = w.getBoundingClientRect(); if (wb.bottom > tail.top + 0.5) note('色带的字碰到下面的名字', `${m.word}: ${Math.round(wb.bottom - tail.top)}，面板高 ${h}`);
      const line = 'Studio Display XDR' + T.sep + (m.kind === 'run' && m.pct != null ? `${T.word.run} 100${S.X[L].unit}` : m.line); tip = Math.max(tip, line.length); if (line.length > 63) note('悬浮提示超过 63 个字符', line);
    }
    for (const [d, v] of mine(D.windows)) {
      const a = { ...S.app0, ...d, lang: L }, w = S.winModel(a, live(v)); S.cut(wv.el, () => wv.set(w)); const el = wv.el, k = `${w.kind}:${w.name}`, cur = el.querySelector('.c-node.cur .c-more'), inn = cur.querySelector('.in'); winMax = Math.max(winMax, el.offsetHeight); if (el.offsetHeight > 584) note('窗口要变高', `${k} ${el.offsetHeight}`); if (inn.offsetHeight > cur.offsetHeight + 0.5) note('窗口正文放不下', `${k}: ${inn.offsetHeight} / ${cur.offsetHeight}`);
      el.querySelectorAll('.c-line .hd').forEach((x) => { if (!vis(x)) return; const l = x.querySelector('.l'), z = x.querySelector('.v'); if (cutX(z) || cutX(l)) note('窗口行名截断', `${l.textContent} | ${z.textContent}`); });
      el.querySelectorAll('.c-sum > div').forEach((x) => { if (x.textContent && x.closest('.sum') && lines(x) > 1) note('小结折行', x.textContent); });
      const f = el.querySelector('footer'), need = [...f.querySelectorAll('.lnk, .btn, .mut')], A = [...f.querySelectorAll('.at > *')], G = [...f.querySelectorAll('.go > *')], sum = (l) => l.reduce((n, x) => n + Math.ceil(wide(x)) + (x.classList.contains('btn') ? 40 : 0), 0) + Math.max(0, l.length - 1) * 20, room = el.querySelector('.c-side').clientWidth - 76 - sum(A) - sum(G); if (A.length && G.length && G[0].textContent) footMin = Math.min(footMin, room); if (A.length && G.length && G[0].textContent && room < 16) note('窗口底部太挤', `${A.map((x) => x.textContent).join(' | ')} || ${G.map((x) => x.textContent).join(' | ')} 只隔 ${room}`);
      const c = el.querySelector('.c-four').getBoundingClientRect(), tail = el.querySelector('.c-tail').getBoundingClientRect(); if (c.bottom > tail.top + 0.5) note('窗口色带的字碰到下面的名字', w.word);
      el.querySelectorAll('.c-acts3 li').forEach((li) => { if (lines(li.children[1]) > 2) note('三步里的一步太长', li.children[1].textContent); });
    }
    for (const [d] of mine(D.menus)) S.menuModel({ ...S.app0, ...d, lang: L }).forEach((l, i) => { if (!l) return; mv.el.style.width = i ? (S.X[L].band === 'turn' && L !== 'en' ? '200px' : '176px') : ''; mv.set(l, L); menuH[i] = Math.max(menuH[i], mv.el.offsetHeight); mv.el.querySelectorAll('button').forEach((b) => { if (cutX(b) || lines(b.firstChild.nodeType === 3 ? { ownerDocument: 0, ...{} } && b : b) > 1 && b.offsetHeight > 40) note('菜单折行', b.textContent + ' ' + b.offsetHeight); }); });
    for (const [lab, val] of [[T.bright.sdr, 100], [T.bright.back, 100], [T.hud.bad, null]]) { hv.set({ lang: L, name: T.bright.ext, label: lab, value: val, bad: val == null }); const x = hv.el.querySelector('.kd'), n = hv.el.querySelector('.num'); if (wide(x) > n.getBoundingClientRect().left - x.getBoundingClientRect().left - 6) note('亮度提示太挤', `${lab} 多 ${Math.round(wide(x) - (n.getBoundingClientRect().left - x.getBoundingClientRect().left - 6))}`); }
    host.remove(); const W = S.words(L), cap = S.X[L].band === 'turn' ? [256, 372] : [256, 416], long = Object.entries(W).filter(([, [p, w]]) => p > cap[0] || w > cap[1]);
    const o = {}; for (const k in bad) o[k] = [...bad[k]].sort((x, y) => y[1] - x[1]).slice(0, 40).map(([t, n]) => `${t} (${n})`);
    return { lang: L, panels: D.panels.length, 量了: seen.size, windows: D.windows.length, menus: D.menus.length, 最高的面板: max, 各种情形的高度: kinds, 行里最小的空: Math.round(gapMin), 底部入口最小间隔: Math.round(linkMin), 说明最多几行: noteMax, 开关名最多几行: swMax, 窗口最高: winMax, 窗口底部最小间隔: footMin, 菜单高: menuH, 悬浮提示最长: tip, 色带太长的词: Object.fromEntries(long), 高于700: [...tall].sort((x, y) => y[1] - x[1]).slice(0, 26).map(([k, h]) => h + ' ' + k), 问题: o };
  };
})();
