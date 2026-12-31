// 八种语言。文字全部来自 data.js，也就是 strings.json 和 strings.<标记>.json，一个字都不在这里写。
// 这里只做两件事：把 {0} 这类占位接回函数；写明每种语言怎么排（文字以外的规矩）。
(() => {
  const S = window.SDM, D = window.L10N, N = '\u00a0';
  // band：stack 是一个字一个字往下挂，turn 是整个词顺时针转 90°。join：句子接句子时中间放什么。comma：读屏用的逗号。unit：百分号怎么写。han：色带大字用的字体
  S.X = {
    zh: { band: 'stack', join: '', comma: '，', unit: '%' },
    en: { band: 'turn', join: ' ', comma: ', ', unit: '%' },
    'zh-Hant': { band: 'stack', join: '', comma: '，', unit: '%' },
    ja: { band: 'stack', join: '', comma: '、', unit: '%' },
    ko: { band: 'stack', join: ' ', comma: ', ', unit: '%' },
    de: { band: 'turn', join: ' ', comma: ', ', unit: N + '%' },
    fr: { band: 'turn', join: ' ', comma: ', ', unit: N + '%' },
    es: { band: 'turn', join: ' ', comma: ', ', unit: N + '%' }
  };
  // 页面上的次序：先两种原文，再六种新的。菜单里的次序是固定的，换到哪种语言都不变，点错了也总在同一个地方找得到
  S.order = ['zh', 'en', 'zh-Hant', 'ja', 'ko', 'de', 'fr', 'es'];
  S.menuOrder = ['de', 'en', 'es', 'fr', 'ko', 'ja', 'zh', 'zh-Hant'];
  const f = (s, ...v) => s.replace(/\{(\d)\}/g, (m, i) => v[i]);
  const link = (J) => {
    const span = (s) => { s = Math.round(s); const m = Math.floor(s / 60), r = s % 60; return s < 60 ? f(J.span.sec, s) : r ? f(J.span.minSec, m, r) : f(J.span.min, m); };
    return { ...J, span,
      sum: { ...J.sum, took: (r, s) => f(J.sum.took, r, span(s)), found: (r) => (r > 1 ? f(J.sum.found[1], r) : J.sum.found[0]), back: (s) => f(J.sum.back, span(s)), fine: (s) => f(J.sum.fine, span(s)) },
      meta: { ...J.meta, wait: (r, s, n) => f(J.meta.wait, r, s, n), round: (r, s) => f(J.meta.round, r, s), sec: (s) => f(J.meta.sec, s), tried: (t) => f(J.meta.tried, t) },
      stage: { ...J.stage, wait: J.stage.wait.map((x) => x.replace('{0}', '{n}')), wait2: J.stage.wait2.map((x) => x.replace('{0}', '{n}')) } };
  };
  // 有两个数要到电脑上才知道：{hz} 是刷新率，{pic} 是现在的分辨率。预览里永远是这两个数
  const fill = (o, l) => (typeof o === 'string' ? o.replace('{hz}', '60').replace('{pic}', ['zh', 'en'].includes(l) ? '2560 × 1440' : `2560${N}×${N}1440`) : Array.isArray(o) ? o.map((x) => fill(x, l)) : o && typeof o === 'object' ? Object.fromEntries(Object.entries(o).map(([k, v]) => [k, fill(v, l)])) : o);
  S.RAW = {}; S.T = {}; S.order.forEach((l) => { S.RAW[l] = link(D[l]); S.T[l] = fill(S.RAW[l], l); });
  S.lang = 'zh';
  S.L = () => S.T[S.lang];
  S.speak = (lang, f) => { const was = S.lang; S.lang = lang; try { return f(); } finally { S.lang = was; } };
  // 一个元素里的百分数跟着它那一层外壳的语言写
  S.unitOf = (el) => S.X[el.closest('[data-l]')?.dataset.l || S.lang].unit;
  // 两份表的结构必须一样，少一个键就报出来
  S.langGaps = (T = S.T) => { const out = [], walk = (a, b, p) => { for (const k in a) { if (!(k in b)) out.push(p + k); else if (typeof a[k] !== typeof b[k] || Array.isArray(a[k]) !== Array.isArray(b[k]) || (Array.isArray(a[k]) && a[k].length !== b[k].length)) out.push(p + k + '≠'); else if (typeof a[k] === 'object' && !Array.isArray(a[k])) walk(a[k], b[k], p + k + '.'); } }; for (const l in T) { walk(T.zh, T[l], l + ':'); walk(T[l], T.zh, 'zh<' + l + ':'); } return out; };
})();
// 菜单里“跟随 Windows”这一项还不在 strings.json 里，是这次建议加的
window.SDM.FOLLOW = { zh: '跟随 Windows', en: 'Same as Windows', 'zh-Hant': '跟隨 Windows', ja: 'Windows と同じ', ko: 'Windows와 동일', de: 'Wie Windows', fr: 'Comme Windows', es: 'Igual que Windows' };
