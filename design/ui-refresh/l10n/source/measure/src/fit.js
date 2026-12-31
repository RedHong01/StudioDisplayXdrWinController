// 每一句话在 208 宽里折几行、最长的一行有多宽。用来改短文字
(() => {
  const S = window.SDM;
  S.fit = (L) => {
    const host = S.html('<div style="position:absolute;left:0;top:0;width:1200px"></div>'); document.body.append(host); const pv = S.panelView(() => {}); host.append(pv.el);
    S.cut(pv.el, () => pv.set(S.panelModel({ ...S.app0, lang: L, panel: true })));
    const side = pv.el.querySelector('.c-side'), box = S.html('<div class="c-body" style="width:208px"></div>'); side.append(box); const W = side.clientWidth - 74; box.style.width = W + 'px'; const T = S.T[L], out = {};
    const put = (tag, cls, t) => { const e = document.createElement(tag); if (cls) e.className = cls; e.innerHTML = t; box.append(e); const lh = parseFloat(getComputedStyle(e).lineHeight), n = Math.round(e.offsetHeight / lh); e.style.whiteSpace = 'nowrap'; e.style.width = 'max-content'; const w = e.offsetWidth; e.remove(); return [n, w]; };
    const h = (t) => put('h3', '', t), p = (t) => put('p', '', t), go = (who, t) => put('p', 'go', `<b>${T.who[who]}</b>${t}`), str = (f) => (typeof f === 'function' ? f('2560\u00a0×\u00a01440') : f);
    for (const [k, v] of Object.entries(T.need)) { const a = (Array.isArray(v) ? v : [v]).map(str); if (typeof a[0] !== 'string') continue; out['need.' + k] = [h(a[0]), ...a.slice(1).map((t, i) => (!t ? null : i === 1 ? go('you', t) : p(t))).filter(Boolean)]; }
    for (const [k, v] of Object.entries(T.body)) { const a = Array.isArray(v) ? v : [v]; out['body.' + k] = a.length > 1 ? [h(str(a[0])), ...a.slice(1).map((t) => p(str(t)))] : [p(str(a[0]))]; }
    for (const [k, v] of Object.entries(T.ask)) { const a = Array.isArray(v) ? v : [v]; out['ask.' + k] = a.length > 1 ? [h(str(a[0])), p(str(a[1]))] : [p(str(a[0]))]; }
    const nt = S.html('<p class="c-note" style="padding:0;width:208px"></p>'); side.append(nt); const note = (t) => { nt.innerHTML = t; nt.style.width = W + 'px'; nt.style.minHeight = 0; const n = Math.round(nt.offsetHeight / 20); nt.style.whiteSpace = 'nowrap'; nt.style.width = 'max-content'; const w = nt.offsetWidth; nt.style.whiteSpace = ''; return [n, w]; };
    for (const [k, v] of Object.entries(T.bright)) if (/Note$|^leave|^endLeave|^lum/.test(k) && typeof v === 'string') out['bright.' + k] = [note(v)];
    const bw = (c, t) => { const e = document.createElement('button'); e.className = c; e.textContent = t; box.append(e); const w = Math.ceil(e.getBoundingClientRect().width); e.remove(); return w; };
    out.btn = Object.fromEntries(Object.entries(T.btn).map(([k, t]) => [k, [bw('btn', t), bw('lnk', t)]])); out.askBtn = Object.fromEntries(Object.entries(T.ask).filter(([, v]) => Array.isArray(v) && v.length > 3).map(([k, v]) => [k, bw('btn', v[2]) + 20 + bw('lnk', v[3])]));
    host.remove(); return out;
  };
  S.fitText = (L) => { const o = S.fit(L), l = []; for (const k in o) if (k !== 'btn' && k !== 'askBtn') l.push(k + ' ' + o[k].map(([n, w]) => `${n}(${w})`).join(' ')); l.push('btn ' + Object.entries(o.btn).map(([k, [a, b]]) => `${k} ${a}/${b}`).join(', ')); l.push('ask 按钮行 ' + JSON.stringify(o.askBtn)); l.push('色带 ' + JSON.stringify(S.words(L))); return l.join('\n'); };
})();
