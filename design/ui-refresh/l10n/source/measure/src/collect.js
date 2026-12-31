// 收集走得到的每一种面板、窗口和菜单，和语言无关：用一种“假语言”，每条文字就是它自己的键
(() => {
  const S = window.SDM, dig = (x) => (typeof x === 'number' || /^\d+$/.test(x) ? '#'.repeat(String(Math.round(x)).length) : x);
  const span = (s) => { s = Math.round(s); return s < 60 ? dig(s) + 's' : dig(Math.floor(s / 60)) + 'm' + (s % 60 ? dig(s % 60) + 's' : ''); };
  const key = (o, p) => (typeof o === 'string' ? p : typeof o === 'function' ? (...v) => (p === 'span' ? span(v[0]) : `${p}(${v.map((x, i) => (['sum.took', 'sum.back', 'sum.fine'].includes(p) && i === v.length - 1 ? span(x) : dig(x))).join()})`) : Array.isArray(o) ? o.map((x, i) => key(x, p + i)) : o && typeof o === 'object' ? Object.fromEntries(Object.entries(o).map(([k, x]) => [k, key(x, p ? p + '.' + k : k)])) : o);
  S.T.key = { ...key(S.T.en, ''), cjk: false, tag: 'en', sep: ': ', stop: '. ' }; S.X.key = { band: 'turn', join: ' ', comma: ', ', unit: '%' }; S.FOLLOW.key = 'follow';
  S.collect = () => {
    const L = 'key', P = new Map(), W = new Map(), M = new Map(), got = new Set(), orig = S.kind, slim = (a) => { const o = {}; for (const k in a) if (JSON.stringify(a[k]) !== JSON.stringify(S.app0[k]) && k !== 'lang') o[k] = a[k]; return o; };
    const lives = []; for (const n of S.nexts) for (const b of S.runs[n].beats) if (b.g) for (const f of [0.98, 0.02]) lives.push([n, b.from + b.d * f]);
    const at = (v) => (v ? S.speak(L, () => S.at(v[0], v[1])) : null), K = lives.map((v) => [v, at(v)]), one = [[['one', 3000], at(['one', 3000])]], none = [[null, null]], done = new Set();
    // 只留下会影响画面的几项，先去掉一大半重复的
    const see = (a0) => {
      if (!a0.panel && !a0.win && !a0.menu) return; const a = { ...a0, lang: L }, id = JSON.stringify(a, (k, v) => (['fresh', 'ext', 'note', 'uac', 'start', 'next'].includes(k) ? undefined : v)); if (done.has(id)) return; done.add(id);
      const V = a.run ? (a.stuck ? one : K) : none;
      if (a.panel) for (const [v, m] of V) { const p = S.panelModel(a, m), k = JSON.stringify([p.word, p.tone, p.rows, p.bright, p.inner, p.links, p.ask]); if (!P.has(k)) P.set(k, [slim(a0), v]); }
      if (a.win) for (const [v, m] of V) { const w = S.winModel(a, m), k = JSON.stringify([w.kind, w.name, w.title, w.desc, w.next, w.meta, w.sums, w.times.map((t) => t.replace(/\d/g, '#')), w.links, w.primary, w.second, w.act]); if (!W.has(k)) W.set(k, [slim(a0), v]); }
      if (a.menu) { const m = S.menuModel(a), k = JSON.stringify(m); if (!M.has(k)) M.set(k, [slim(a0), null]); }
    };
    let n = 0; S.kind = (a, ...r) => { n++; see(a); return orig(a, ...r); };
    // see 里面也会调 S.kind：先换回来再算
    const hook = S.kind; S.kind = (a, ...r) => { S.kind = orig; try { return hook(a, ...r); } finally { S.kind = again; } }; const again = S.kind;
    const g = S.walk({ chunk: 1e9, most: 1 }); let s; do s = g.next(); while (!s.done); S.kind = orig; const list = [...P.values(), ...W.values(), ...M.values()];
    return JSON.stringify({ states: s.value.states, seen: done.size, bad: s.value.bad, panels: [...P.values()], windows: [...W.values()], menus: [...M.values()] });
  };
})();
