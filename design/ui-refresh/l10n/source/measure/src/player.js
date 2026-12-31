// 自动播放：各种结局连着放。每一帧只把"第几毫秒"换成窗口该显示的内容，动效由窗口自己做。
(() => {
  const S = window.SDM, H = S.html, T0 = S.T0;
  const run = (n, t0 = T0) => ({ len: S.runs[n].len, at: (x) => S.at(n, Math.min(x, S.runs[n].len - 1), { t0 }), real: S.runs[n].real, speed: S.runs[n].speed, guess: S.runs[n].guess });
  const hold = (n, ms, act = 0, ticks, t0 = T0) => ({ len: ms, at: () => S.finish(n, { t0, act, ticks }), real: 0 });
  const later = T0 + 77 + 41;
  S.films = {
    one: [run('one'), hold('one', 3400)], two: [run('two'), hold('two', 3400)],
    replug: [run('replug'), hold('replug', 4200), hold('replug', 2400, 1, ['14:03']), hold('replug', 1700, 2, ['14:03', '14:04']), run('one', later), hold('one', 3400, 0, [], later)],
    reboot: [run('reboot'), hold('reboot', 4600)], lid: [run('lid'), hold('lid', 4600)], multi: [run('multi'), hold('multi', 4200)], failed: [run('failed'), hold('failed', 4600)], broken: [run('broken'), hold('broken', 4200)], turnon: [run('turnon'), hold('turnon', 4600)], gone: [run('gone'), hold('gone', 4600)]
  };
  S.nexts = [...Object.keys(S.films), 'no5k'];
  for (const n in S.films) { let x = 0; S.films[n].forEach((p) => { p.from = x; x += p.len; }); S.films[n].len = x; }

  S.player = (host) => {
    const names = Object.keys(S.films), st = { film: 'one', x: 0, on: !S.still, seen: false, last: 0, id: 0, lang: S.lang };
    const el = H(`<div class="pl"><div class="seg pl-films" role="group">${names.map((n) => `<button data-n="${n}"></button>`).join('')}</div>
      <div class="stage"><div class="dark" aria-hidden="true"><span></span></div></div>
      <div class="pl-bar"><button class="pl-go"><svg viewBox="0 0 16 16" aria-hidden="true"><path class="p1" fill="currentColor" d="M3 2h4v12H3zM9 2h4v12H9z"/><path class="p2" fill="currentColor" d="M3 1l11 7-11 7z"/></svg></button>
        <div class="pl-track" role="slider" tabindex="0" aria-valuemin="0" aria-valuemax="100"><span class="marks"></span><i class="b"></i><i class="t"></i></div><span class="mono pl-time"></span></div></div>`);
    host.replaceChildren(el);
    const $ = (q) => el.querySelector(q), view = S.repairView((id) => { if (id === 'win:close') { jump(0); view.open(); } }), stage = $('.stage'), track = $('.pl-track'); stage.prepend(view.el);
    const words = () => S.P[st.lang].pl, film = () => S.films[st.film];
    const find = (x) => film().find((p) => x < p.from + p.len) || film()[film().length - 1];
    const show = () => {
      const f = film(), p = find(st.x), W = words(), m = S.speak(st.lang, () => p.at(st.x - p.from)); view.set(m);
      stage.classList.toggle('black', !!m.black); track.style.setProperty('--p', st.x / f.len); track.setAttribute('aria-valuenow', Math.round(st.x / f.len * 100)); track.setAttribute('aria-valuetext', m.word + S.T[st.lang].sep + m.title);
      const g = S.runs[m.rec].guess, t = m.kind === 'running' ? W.run(S.mmss(m.real), p.speed, g) : m.kind === 'waiting' ? W.wait : W.used(m.used, g); if ($('.pl-time').textContent !== t) $('.pl-time').textContent = t;
    };
    const pick = (n, x = 0) => {
      st.film = n; st.x = x; const f = film(); el.querySelectorAll('.pl-films button').forEach((b) => b.setAttribute('aria-pressed', b.dataset.n === n));
      const marks = []; f.forEach((p) => { let was = -2; for (let k = 0; k < p.len; k += 60) { const s = p.at(k).step; if (s !== was) { marks.push((p.from + k) / f.len); was = s; } } });
      $('.marks').innerHTML = marks.map((m) => `<i style="left:${m * 100}%"></i>`).join(''); S.cut(view.el, show);
    };
    const speak = (lang) => { st.lang = lang; const P = S.P[lang], W = P.pl; $('.pl-films').setAttribute('aria-label', W.group); track.setAttribute('aria-label', W.track); $('.pl-go').setAttribute('aria-label', st.on ? W.pause : W.play); el.querySelectorAll('.pl-films button').forEach((b) => { b.textContent = P.films[b.dataset.n]; }); $('.dark span').textContent = P.sys.black; show(); };
    const jump = (x) => { st.x = Math.max(0, Math.min(film().len - 1, x)); S.cut(view.el, show); };
    const go = (on) => { st.on = on; el.classList.toggle('off', !on); $('.pl-go').setAttribute('aria-label', on ? words().pause : words().play); if (on) tick(); };
    const tick = () => { cancelAnimationFrame(st.id); st.last = 0; if (!st.on || !st.seen || document.hidden) return; st.id = requestAnimationFrame(frame); };
    const frame = (t) => {
      if (!st.on || !st.seen || document.hidden) return; const dt = st.last ? Math.min(80, t - st.last) : 0; st.last = t; st.x += dt / S.slow;
      if (st.x >= film().len) { pick(names[(names.indexOf(st.film) + 1) % names.length]); view.open(); } else show();
      st.id = requestAnimationFrame(frame);
    };
    $('.pl-films').onclick = (e) => { const b = e.target.closest('button'); if (!b) return; pick(b.dataset.n); view.open(); go(true); };
    $('.pl-go').onclick = () => go(!st.on);
    const at = (e) => { const r = track.getBoundingClientRect(); jump((e.clientX - r.left) / r.width * film().len); }; let was = false;
    track.addEventListener('pointerdown', (e) => { track.setPointerCapture(e.pointerId); was = st.on; go(false); at(e); });
    track.addEventListener('pointermove', (e) => { if (track.hasPointerCapture(e.pointerId)) at(e); }); track.addEventListener('pointerup', () => { if (was) go(true); });
    track.addEventListener('keydown', (e) => { const d = { ArrowRight: 1000, ArrowLeft: -1000, PageUp: 4000, PageDown: -4000 }[e.key]; if (d) jump(st.x + d); else if (e.key === ' ') go(!st.on); else if (e.key === 'Home') jump(0); else return; e.preventDefault(); });
    new IntersectionObserver((l) => { st.seen = l[l.length - 1].isIntersecting; tick(); }, { threshold: 0.25 }).observe(stage); document.addEventListener('visibilitychange', tick);
    speak(S.lang); pick('one'); go(st.on); return { pick, jump, go, st, view, show, speak };
  };
})();
