// 动效工具。只有位移、裁切、透明度、高度和抖点重绘，都是放一次就停；WPF 里各有对应做法。
(() => {
  const S = window.SDM;
  S.still = matchMedia('(prefers-reduced-motion: reduce)').matches; // 系统关掉动画时，一切直接到终点
  S.mute = false; // 静态稿和拖时间轴时用
  S.slow = 1;     // 慢放倍数
  S.OUT = 'cubic-bezier(.16, 1, .3, 1)'; // 进场，取自网站
  S.IN = 'cubic-bezier(.5, 0, .8, .2)';  // 收起
  const off = () => S.still || S.mute;

  S.quiet = (f) => { const o = S.mute; S.mute = true; try { return f(); } finally { S.mute = o; } };
  S.setSlow = (k) => { S.slow = k; document.documentElement.style.setProperty('--slow', k); };

  S.play = (el, frames, dur, { delay = 0, ease = S.OUT, fill = 'backwards', pseudo } = {}) => {
    if (!el || off()) return Promise.resolve();
    const a = el.animate(frames, { duration: dur * S.slow, delay: delay * S.slow, easing: ease, fill, pseudoElement: pseudo });
    return a.finished.then(() => a, () => a);
  };

  // 逐帧的只有数字和抖点。同一个对象再来一段，上一段就停
  const running = new WeakMap();
  S.stop = (o) => { const c = running.get(o); if (c) { cancelAnimationFrame(c.id); running.delete(o); } };
  S.tween = (o, dur, f, { delay = 0, ease = (k) => (k >= 1 ? 1 : 1 - Math.pow(2, -10 * k)), end } = {}) => {
    S.stop(o); if (off()) { f(1); end && end(); return; }
    const c = {}, t0 = performance.now() + delay * S.slow; running.set(o, c);
    const step = (t) => { const k = Math.min(1, Math.max(0, (t - t0) / (dur * S.slow))); f(ease(k)); if (k < 1) c.id = requestAnimationFrame(step); else { running.delete(o); end && end(); } };
    c.id = requestAnimationFrame(step);
  };

  // 换字：旧字向上走，新字从下面进，外面是一道裁切缝
  S.roll = (el, text, { delay = 0, dur = 480 } = {}) => {
    const old = el.dataset.t; if (old === text) return;
    el.dataset.t = text; el.replaceChildren(S.html(`<span>${text || '&nbsp;'}</span>`));
    if (old === undefined || off()) return;
    const a = S.html(`<span class="out" aria-hidden="true">${old}</span>`); el.append(a);
    S.play(el.firstChild, [{ transform: 'translateY(102%)' }, { transform: 'none' }], dur, { delay });
    S.play(a, [{ transform: 'none' }, { transform: 'translateY(-102%)' }], dur, { delay, fill: 'both' }).then(() => a.remove());
  };

  // 高度从旧到新，下面的内容跟着走，不跳
  S.box = (el, change, { dur = 460 } = {}) => {
    const live = !off() && el.isConnected, a = live ? el.offsetHeight : 0;
    el.getAnimations().forEach((x) => x.id === 'box' && x.cancel());
    change(); if (!live) return;
    const b = el.offsetHeight; if (Math.abs(a - b) < 1) return;
    el.animate([{ height: a + 'px', overflow: 'hidden' }, { height: b + 'px', overflow: 'hidden' }], { duration: dur * S.slow, easing: S.OUT, id: 'box' });
  };

  // 新内容轻轻浮上来
  S.rise = (list, { delay = 0, gap = 40, by = 10, dur = 420 } = {}) => [...list].forEach((n, i) =>
    S.play(n, [{ opacity: 0, transform: `translateY(${by}px)` }, { opacity: 1, transform: 'none' }], dur, { delay: delay + i * gap }));
  S.say = (el, html, opt) => { if (el.dataset.h === html) return; el.dataset.h = html; el.innerHTML = html; S.rise(el.children, opt); };

  // 数字压在线上走：先量好终点，再让 CSS 过渡过去，数字同时数过去
  S.press = (box, pct) => {
    const n = box.querySelector('.n'), b = n.querySelector('b'), from = +(b.dataset.v ?? pct);
    S.stop(b); b.dataset.v = pct; b.textContent = pct;
    const w = n.offsetWidth, x = pct / 100 * Math.max(0, box.offsetWidth - w);
    n.style.transform = `translateX(${x}px)`;
    box.style.setProperty('--x', (pct > 0 ? x + w * 0.4 : 0) + 'px'); box.style.setProperty('--r', x + w + 'px');
    box.style.setProperty('--d', Math.max(0, box.offsetWidth - x - w - 30) + 'px');
    if (from !== pct) S.tween(b, 700, (k) => { b.textContent = Math.round(from + (pct - from) * k); });
  };
  S.fit = (box, f) => new ResizeObserver(() => S.quiet(f)).observe(box);

  // 日志：新的一行从下面加进来，超过五行，最早的从上面离开
  S.log = (ol, list, max = 5) => {
    const key = (l) => l[0] + l[1], have = [...ol.children].map((x) => x.dataset.k), want = list.slice(-max);
    if (have.length === want.length && want.every((l, i) => key(l) === have[i])) return;
    const row = (l) => S.html(`<li data-k="${key(l)}"><span class="mono mut">${l[0]}</span><span>${l[1]}</span></li>`);
    const keep = want.filter((l) => have.includes(key(l))).length, shift = have.length - keep;
    if (off() || !have.length || keep === 0) { ol.replaceChildren(...want.map(row)); if (!off()) S.rise(ol.children, { gap: 30 }); return; }
    const h = ol.firstChild.offsetHeight; ol.replaceChildren(...want.map((l) => { const n = row(l); n.fresh = !have.includes(key(l)); return n; }));
    [...ol.children].forEach((n, i) => {
      if (!n.fresh) { if (shift) S.play(n, [{ transform: `translateY(${shift * h}px)`, opacity: i === 0 ? 0.4 : 1 }, { transform: 'none', opacity: 1 }], 460); return; }
      S.play(n, [{ clipPath: 'inset(0 100% 0 0)' }, { clipPath: 'inset(0 0 0 0)' }], 620);
    });
  };

  // 抖点溶解：每个格子按自己的阈值换成新图，做法来自网站的作品切换
  S.dissolve = (cv, draw, dur = 660, opt) => {
    const g = cv.getContext('2d', { willReadFrequently: true }), w = cv.width, h = cv.height;
    const was = opt && opt.blank ? g.createImageData(w, h) : g.getImageData(0, 0, w, h);
    S.stop(cv); draw(); if (off()) return;
    const now = g.getImageData(0, 0, w, h), mid = g.createImageData(w, h);
    const A = new Uint32Array(was.data.buffer), B = new Uint32Array(now.data.buffer), O = new Uint32Array(mid.data.buffer);
    S.tween(cv, dur, (k) => {
      for (let y = 0, i = 0; y < h; y++) for (let x = 0; x < w; x++, i++) O[i] = S.bayer(x, y) * 0.8 + S.hash(x, y) * 0.2 < k ? B[i] : A[i];
      g.putImageData(mid, 0, 0);
    }, { ease: (k) => k, delay: opt && opt.delay });
  };

  // 静态出图或拖时间轴：关掉 CSS 过渡，直接落在终点
  S.cut = (el, f) => { el.classList.add('cut'); S.quiet(f); void el.offsetWidth; requestAnimationFrame(() => el.classList.remove('cut')); };
})();
