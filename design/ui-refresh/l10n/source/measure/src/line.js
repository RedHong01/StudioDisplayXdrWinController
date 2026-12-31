// 悬线的三个视图：面板、修复窗口、右键菜单。
// set(model) 只改有变化的地方；所有动作都带 data-do，交给外面的状态机决定。
// 视图里没有写死的字：每个字都来自 model，所以换语言就是换一份 model。
(() => {
  const S = window.SDM, H = S.html, still = () => S.still || S.mute;

  /* ---------- 小件 ---------- */
  // 换字：旧字往下掉，新字从上面落下来
  const drop = (el, text, tag = 'b', delay = 0, dur = 400) => {
    const old = el.dataset.t; if (old === text) return;
    // 只是数字在走：直接换，不然每一秒都在翻
    if (old && el.firstElementChild && /\d/.test(text) && old.replace(/\d+/g, '#') === text.replace(/\d+/g, '#')) { el.dataset.t = text; el.firstElementChild.textContent = text; return; }
    const col = old !== undefined ? getComputedStyle(el).color : ''; el.dataset.t = text;
    const n = H(`<${tag}>${text || '&nbsp;'}</${tag}>`); el.replaceChildren(n);
    if (old === undefined || still()) return;
    const o = H(`<${tag} class="out" aria-hidden="true">${old || '&nbsp;'}</${tag}>`); o.style.color = el.dataset.c || col; el.append(o);
    S.play(n, [{ transform: 'translateY(-102%)' }, { transform: 'none' }], dur, { delay });
    S.play(o, [{ transform: 'none' }, { transform: 'translateY(102%)' }], dur, { delay, fill: 'both' }).then(() => o.remove());
  };
  // 语言写在外壳上：字体、断行和读屏的发音都跟着它
  const speak = (el, lang) => { if (el.dataset.l === lang) return false; el.dataset.l = lang; el.lang = S.T[lang].tag; el.classList.toggle('la', !S.T[lang].cjk); el.querySelectorAll('.c-pct small').forEach((x) => { x.textContent = S.X[lang].unit; }); return true; };

  // 色带换色：新颜色从上往下铺，旧颜色退到底
  const tone = (ban, t) => {
    const was = ban.dataset.tone; if (was === t) return;
    const c = getComputedStyle(ban).color; ban.querySelectorAll('.c-four > span').forEach((x) => { x.dataset.c = c; });
    ban.dataset.tone = t; if (!was || still()) return;
    const w = H(`<i class="wash" data-tone="${was}" style="transform-origin:bottom"></i>`); ban.prepend(w);
    S.play(w, [{ transform: 'none' }, { transform: 'scaleY(0)' }], 420, { fill: 'both' }).then(() => w.remove());
  };
  // 色带上的词：中文是四个字往下挂，西文没有竖排的字，整个词转过来挂着，像书脊
  const banner = (ban, m) => {
    const cjk = S.X[m.lang].band === 'stack', bits = cjk ? [...m.word] : [m.word], kind = cjk ? 'cjk' : 'latin', shape = bits.map((x) => (x === ' ' ? '_' : '#')).join(''); let box = ban.querySelector('.c-four');
    if (!box.classList.contains(kind) || box.dataset.s !== shape) {
      const first = !box.children.length, n = H(`<div class="c-four ${kind}" data-s="${shape}" aria-hidden="true">${bits.map((x) => (x === ' ' ? '<span class="sp"></span>' : '<span></span>')).join('')}</div>`);
      if (!first && !still()) { [...n.children].forEach((x) => { x.dataset.t = ''; }); const o = box; o.classList.add('gone'); S.play(o, [{ transform: 'none', opacity: 1 }, { transform: 'translateY(60px)', opacity: 0 }], 200, { ease: S.IN, fill: 'both' }).then(() => o.remove()); o.before(n); } else box.replaceWith(n);
      box = n;
    }
    tone(ban, m.tone); [...box.children].forEach((x, i) => drop(x, bits[i], 'b', i * 45, cjk ? 400 : 460));
    const on = ban.classList.contains('pctd'); ban.classList.toggle('pctd', m.pct != null);
    // 百分比：平时跟着走，跳得远的时候半秒数过去。读屏的人可以随时读到它，但它不会自己念出来
    const bar = ban.querySelector('.pb'), n = ban.querySelector('.c-pct span'), put = (v) => { const t = String(Math.round(v)); if (n.textContent !== t) n.textContent = t; };
    bar.hidden = m.pct == null; if (m.pct == null) { S.stop(n); return; }
    const from = +(bar.getAttribute('aria-valuenow') || m.pct), now = Math.round(m.pct); bar.setAttribute('aria-valuenow', now); bar.setAttribute('aria-label', S.T[m.lang].btn.repair);
    if (on && now - from >= 4 && !still()) { ban.dataset.to = now; S.tween(n, 500, (k) => put(from + (+ban.dataset.to - from) * k), { end: () => { delete ban.dataset.to; } }); } else if (ban.dataset.to) ban.dataset.to = now; else put(m.pct);
  };
  const bannerHtml = `<div class="c-ban"><div class="c-four" aria-hidden="true"></div><div class="c-tail"><div class="c-name">Studio Display XDR</div><div class="c-pct" aria-hidden="true"><span></span><small>%</small></div></div><i class="pb vh" role="progressbar" aria-valuemin="0" aria-valuemax="100" hidden></i></div>`;
  const node = (id, label, tag) => H(`<li class="c-node" data-id="${id}"><i class="dash"></i><i class="seg"></i><i class="tick"></i><span class="car"><i class="sq"></i></span><${tag} class="hd"><span class="l">${label}</span><span class="v mono"></span></${tag}></li>`);
  const text = (el, t) => { if (el.textContent !== t) el.textContent = t; };
  // 正文：内容变了才换，新内容轻轻落下来
  const body = (box, html, delay = 90) => {
    if (box.dataset.h === html) return; const first = !box.dataset.h; box.dataset.h = html; box.innerHTML = html ? `<div class="c-body">${html}</div>` : '';
    if (html && !still()) S.rise(box.firstElementChild.children, { by: -8, gap: 35, delay: first ? delay : 0, dur: 360 });
  };

  // 线从上往下接，从下往上断。每行一段，前一段到头，后一段才开始
  const GROW = [70, 72, 80, 98, 170], BACK = [40, 40, 45, 50, 70];
  const flow = (els, want) => {
    let g = 0, b = 0; const put = (li, w, d) => { li.style.setProperty('--w', w / 1000 + 's'); li.style.setProperty('--d', d / 1000 + 's'); };
    els.forEach((li, i) => { const a = +(li.dataset.f || 0); if (want[i] > a) { put(li, g, GROW[i]); g += GROW[i]; } else if (want[i] === a) put(li, 0, 420); });
    for (let i = els.length - 1; i >= 0; i--) if (want[i] < +(els[i].dataset.f || 0)) { put(els[i], b, BACK[i]); b += BACK[i]; }
    els.forEach((li, i) => { li.dataset.f = want[i]; li.style.setProperty('--f', want[i]); });
    return { g, b };
  };

  /* ---------- 面板 ---------- */
  S.panelView = (act) => {
    const el = H(`<section class="shell c" role="dialog" aria-label="Studio Display XDR" tabindex="-1">${bannerHtml}<div class="c-side"><p class="vh" role="status"></p><ol class="c-line"></ol>
      <div class="c-bright"><div class="cap2"><span class="nm"></span><span class="num"></span><span class="kd"></span></div><div class="c-track" ${S.sliderAttrs('')}><i class="bar3"></i><i class="th"></i></div></div><p class="c-note"></p>
      <div class="c-lap"><div class="cap2"><span class="nm"></span><span class="kd"></span><span class="num"></span></div><div class="c-track" ${S.sliderAttrs('')}><i class="bar3"></i><i class="th"></i></div></div>
      <footer class="c-foot"><div class="ask"><div></div></div><div class="links"></div></footer></div></section>`);
    const $ = (q) => el.querySelector(q), ban = $('.c-ban'), list = $('.c-line'), track = $('.c-track'), rows = {}; let was = null, src = 'sdr';
    // 开关 HDR，外屏调的就换成另一种亮度，数也换成那一种的
    const paint = S.slider(track, { handle: '.th', off: () => $('.c-bright').classList.contains('off'), of: () => src });
    S.watch(track, () => { if (!$('.c-bright').classList.contains('off')) $('.num').innerHTML = `${S.level[src]}<small>${S.unitOf(el)}</small>`; });
    // 内屏另外一个控件，不挂在线上：线只属于外屏
    const lap = $('.c-lap'), track2 = $('.c-lap .c-track');
    S.slider(track2, { handle: '.th', off: () => lap.classList.contains('off'), of: () => 'lap' });
    S.watch(track2, () => { if (!lap.classList.contains('none')) $('.c-lap .num').innerHTML = `${S.level.lap}<small>${S.unitOf(el)}</small>`; });

    const set = (m) => {
      if (speak(el, m.lang) && was && was.bright.on) $('.num').innerHTML = `${S.level[src]}<small>${S.unitOf(el)}</small>`; banner(ban, m); text($('.vh'), m.say);
      m.rows.forEach((r) => {
        let li = rows[r.id];
        if (!li) { li = rows[r.id] = node(r.id, r.label, 'button'); li.append(H('<div class="c-more"><div class="in"></div></div>')); li.querySelector('.hd').dataset.do = 'row:' + r.id; list.append(li); }
        text(li.querySelector('.l'), r.label);
      });
      const els = m.rows.map((r) => rows[r.id]), time = flow(els, m.rows.map((r) => (r.st === 'ok' ? 1 : 0)));
      m.rows.forEach((r) => {
        const li = rows[r.id], hd = li.querySelector('.hd'); li.dataset.st = r.st; if (r.cut) li.dataset.cut = r.cut; else delete li.dataset.cut;
        drop(li.querySelector('.v'), r.v, 'span', parseFloat(li.style.getPropertyValue('--w')) * 1000 || 0, 300);
        if (r.body) body(li.querySelector('.in'), r.body);
        li.classList.toggle('open', !!r.body); hd.setAttribute('aria-expanded', !!r.body);
        // 点了没有东西可看的行不装成按钮
        li.classList.toggle('flat', !r.can); if (r.can) hd.removeAttribute('aria-disabled'); else hd.setAttribute('aria-disabled', 'true'); hd.tabIndex = r.can ? 0 : -1;
      });
      const b = $('.c-bright'), on = m.bright.on, wasOn = was && was.bright.on, other = src !== m.bright.src, comma = S.X[m.lang].comma;
      text($('.nm'), m.bright.name); text($('.kd'), m.bright.label); track.setAttribute('aria-label', m.bright.name + comma + m.bright.say); track.tabIndex = on ? 0 : -1; track.setAttribute('aria-disabled', !on);
      const n = m.inner; text($('.c-lap .nm'), n.name); text($('.c-lap .kd'), n.note); lap.classList.toggle('off', !n.on); lap.classList.toggle('none', !n.known); $('.c-lap .num').innerHTML = n.known ? `${S.level.lap}<small>${S.unitOf(el)}</small>` : '—';
      track2.setAttribute('aria-label', n.name + comma + n.label + (n.note ? comma + n.note : '')); track2.tabIndex = n.on ? 0 : -1; track2.setAttribute('aria-disabled', !n.on);
      if (other) { src = m.bright.src; track.classList.remove('drag'); paint(); } mute(track, on ? '' : '—', S.level[src]); mute(track2, n.known ? '' : '—', S.level.lap);
      const nt = $('.c-note'), nh = m.bright.note + (m.bright.act ? ` <button class="lnk" ${m.bright.act.wait ? `data-was="${m.bright.act.do}" aria-disabled="true"` : `data-do="${m.bright.act.do}"`}>${m.bright.act.label}</button>` : ''); if (nt.dataset.h !== nh) { nt.dataset.h = nh; nt.innerHTML = nh; S.play(nt, [{ opacity: 0 }, { opacity: 1 }], 260); }
      b.classList.toggle('off', !on);
      if (!on) $('.num').textContent = '—'; else if (!wasOn || other) { $('.num').innerHTML = `${S.level[src]}<small>${S.unitOf(el)}</small>`; if (was && !wasOn) reach(time.g); }
      foot(m); was = m;
    };
    // 数字写"—"的时候，读屏也不念一个假的数
    const mute = (el, none, v) => { el.dataset.none = none; el.setAttribute('aria-valuetext', none || v + S.unitOf(el)); };
    // 线拐弯，把滑块推到现在的亮度
    const reach = (delay, dur = 380) => {
      const x = $('.th').offsetLeft;
      S.play($('.bar3'), [{ transform: 'scaleX(0)' }, { transform: 'none' }], dur, { delay }); S.play($('.th'), [{ transform: `translateX(${-x}px)`, opacity: 0 }, { opacity: 1, offset: 0.08 }, { transform: 'none', opacity: 1 }], dur, { delay });
    };
    const foot = (m) => {
      const f = $('.c-foot'), a = f.querySelector('.ask > div'), l = f.querySelector('.links');
      const html = m.links.map((x) => `<button class="lnk" data-do="${x.do}">${x.label}</button>`).join('');
      if (l.dataset.h !== html) { l.dataset.h = html; l.innerHTML = html; S.play(l, [{ opacity: 0 }, { opacity: 1 }], 240); }
      if (m.ask) { const h = `<section role="group" aria-label="${m.ask.title}"><h3>${m.ask.title}</h3><p>${m.ask.text}</p><div class="acts"><button class="btn" data-do="${m.ask.yes.do}">${m.ask.yes.label}</button><button class="lnk" data-do="${m.ask.no.do}">${m.ask.no.label}</button></div></section>`; if (a.dataset.h !== h) { a.dataset.h = h; a.innerHTML = h; } }
      f.classList.toggle('asking', !!m.ask);
    };
    el.addEventListener('click', (e) => { const b = e.target.closest('[data-do]'); if (b && el.contains(b) && b.getAttribute('aria-disabled') !== 'true') act(b.dataset.do, b); });
    el.addEventListener('keydown', (e) => {
      if (!['ArrowDown', 'ArrowUp'].includes(e.key) || !e.target.matches('.hd')) return;
      const a = [...el.querySelectorAll('button.hd')].filter((x) => x.tabIndex >= 0), i = a.indexOf(e.target) + (e.key === 'ArrowDown' ? 1 : -1); // 方向键停在最后一行：再往下是滑块，按着不放会把屏幕调暗
      if (a[i]) a[i].focus(); e.preventDefault();
    });

    // 弹出：跟着线走的次序，每一样都等线到了才出来。纸从任务栏升起，线从上面落下来，最后停在亮度上
    const open = () => {
      el.getAnimations().forEach((a) => a.cancel());
      S.play(el, [{ clipPath: 'inset(100% -60px -60px -60px)', transform: 'translateY(14px)' }, { clipPath: 'inset(-60px -60px -60px -60px)', transform: 'none' }], 260);
      [...ban.querySelectorAll('.c-four > span > b')].forEach((x, i) => S.play(x, [{ transform: 'translateY(-102%)' }, { transform: 'none' }], 380, { delay: 50 + i * 40 }));
      S.play($('.c-tail'), [{ opacity: 0 }, { opacity: 1 }], 300, { delay: 160 });
      let t = 40;
      Object.values(rows).forEach((li, i) => {
        const f = +li.dataset.f; if (f) S.play(li.querySelector('.seg'), [{ transform: 'scaleY(0)' }, { transform: `scaleY(${f})` }], GROW[i], { delay: t, ease: 'linear' });
        S.play(li.querySelector('.tick'), [{ transform: 'scaleX(0)' }, {}], 200, { delay: t }); S.play(li.querySelector('.sq'), [{ transform: 'scale(0)' }, {}], 240, { delay: t });
        S.play(li.querySelector('.hd'), [{ opacity: 0, transform: 'translateX(-8px)' }, { opacity: 1, transform: 'none' }], 260, { delay: t }); S.play(li.querySelector('.c-more'), [{ opacity: 0 }, { opacity: 1 }], 260, { delay: t + 30 });
        t += GROW[i];
      });
      if (was && was.bright.on) reach(t - 60, 340);
      [$('.cap2'), $('.c-note'), lap].forEach((x) => S.play(x, [{ opacity: 0 }, { opacity: 1 }], 240, { delay: t - 60 }));
    };
    const close = () => S.play(el, [{ clipPath: 'inset(-60px -60px -60px -60px)', transform: 'none', opacity: 1 }, { opacity: 1, offset: 0.7 }, { clipPath: 'inset(100% -60px -60px -60px)', transform: 'translateY(14px)', opacity: 0 }], 150, { ease: S.IN, fill: 'forwards' });
    return { el, set, open, close, track };
  };

  /* ---------- 修复窗口 ---------- */
  const X = '<svg viewBox="0 0 10 10" stroke="currentColor" fill="none" aria-hidden="true"><path d="M0 0l10 10M10 0L0 10"/></svg>';
  S.repairView = (act) => {
    const el = H(`<section class="shell c-win" role="dialog" tabindex="-1">${bannerHtml}<div class="c-side"><p class="vh" role="status"></p><div class="cap"><button data-do="win:close">${X}</button></div><ol class="c-line"></ol><footer><i class="turn"></i><div class="acts at"></div><div class="acts go"></div></footer></div></section>`);
    const $ = (q) => el.querySelector(q), ban = $('.c-ban'), list = $('.c-line'); let cur = -1, stage = '', pass = 0;
    const rows = [0, 1, 2, 3, 4].map((i) => { const li = node('s' + i, '', 'div'); li.append(H('<div class="c-sum"><div></div></div>'), H('<div class="c-more"><div class="in"></div></div>')); if (i === 4) li.classList.add('last'); list.append(li); return li; });
    const end = node('end', '', 'div'); end.classList.add('end3'); end.append(H('<div class="c-more"><div class="in"></div></div>')); list.append(end); rows.push(end);

    const set = (m) => {
      const at = m.kind === 'done' ? 5 : m.step, moved = cur !== at;
      if (speak(el, m.lang)) { el.setAttribute('aria-label', m.label); const x = $('.cap button'); x.title = m.shut; x.setAttribute('aria-label', m.shut); m.steps.forEach((s, i) => text(rows[i].querySelector('.l'), s)); }
      banner(ban, { lang: m.lang, tone: m.tone, word: m.word, pct: m.kind === 'running' ? m.pct : null });
      // 读屏：换一步念一次；屏幕黑下去、亮回来也各念一次
      const key = m.lang + m.kind + m.name + m.act + !!m.black; if (key !== stage) { const lit = stage && !m.black && stage.endsWith('true'); stage = key; $('.vh').textContent = m.black ? S.T[m.lang].black[0] : lit ? S.T[m.lang].black[1] : m.say; }
      el.classList.toggle('fin', m.kind === 'done');
      if (moved && !still() && cur >= 0 && at === cur + 1) { // 方块滑到下一个横头，再交给下一行
        const a = rows[cur], b = rows[at], id = ++pass; [a, b].forEach((x) => x.classList.add('pass'));
        setTimeout(() => { if (id === pass) rows.forEach((x) => x.classList.remove('pass')); }, 470 * S.slow);
      }
      rows.forEach((li, i) => {
        const st = i < at ? 'ok' : i > at ? 'todo' : m.kind === 'running' ? 'now' : m.kind === 'done' ? 'ok' : 'cut', f = st === 'ok' ? 1 : st === 'now' ? m.f : 0;
        const live = st === 'now' && li.dataset.st === 'now' && Math.abs(f - +li.dataset.f) < 0.25;
        li.toggleAttribute('data-live', live && !S.mute);
        if (li.dataset.f !== String(f)) { li.dataset.f = f; li.style.setProperty('--f', f); }
        li.dataset.st = st; if (st === 'cut') li.dataset.cut = m.tone;
        li.classList.toggle('cur', i === at);
        if (i < 5) {
          const v = li.querySelector('.v'), t = i < at ? m.times[i] || '' : i === at ? m.meta : '';
          if (i === at && live && v.firstElementChild) { if (v.dataset.t !== t) { v.dataset.t = t; v.firstElementChild.textContent = t; } } else drop(v, t, 'span', 0, 300);
          const sum = i < at ? m.sums[i] || '' : ''; if (sum) text(li.querySelector('.c-sum > div'), sum); li.classList.toggle('sum', !!sum);
        }
        if (i === at) body(li.querySelector('.in'), S.saying([m.title, m.desc, m.next]) + (m.acts ? acts(m) : ''), moved ? 140 : 0);
      });
      if (m.acts) mark(m);
      // 右下角：主按钮在最右。提问时反过来，"不做"放在刚才那个按钮的位置上，手快连点两下也不会点到"做"
      const say = (x) => `<button class="${x.plain || x === m.second ? 'lnk' : 'btn'}" data-do="${x.do}">${x.label}</button>`, two = (m.asking ? [m.primary, m.second] : [m.second, m.primary]).filter(Boolean);
      const l = m.links.map((x) => `<button class="lnk" data-do="${x.do}">${x.label}</button>`).join(''), r = two.length ? two.map(say).join('') : `<span class="mut">${m.note || ''}</span>`; el.classList.toggle('asking', !!m.asking);
      [['.at', l], ['.go', r]].forEach(([q, h]) => { const b = $('footer ' + q); if (b.dataset.h === h) return; const first = b.dataset.h === undefined; b.dataset.h = h; b.innerHTML = h; tall(); if (!first) S.play(b, q === '.go' && m.primary ? [{ clipPath: 'inset(0 0 100% 0)' }, { clipPath: 'inset(0 0 0 0)' }] : [{ opacity: 0 }, { opacity: 1 }], 300, { delay: m.kind === 'done' ? 420 : 80 }); });
      cur = at; tall();
    };
    // 窗口平时一样高。字放大了、放不下的时候，窗口跟着长高，不藏字
    const tall = () => { const h = 48 * 5 + 102 + rows.reduce((n, li) => n + (li.classList.contains('sum') ? li.querySelector('.c-sum > div').scrollHeight - 4 : 0), 0), box = rows[Math.min(5, Math.max(0, cur))]?.querySelector('.in'), need = Math.ceil(h + (box ? box.offsetHeight : 0) + (cur === 5 ? 14 : 0) + 12), v = need > 584 ? need + 'px' : ''; if (el.style.height !== v) el.style.height = v; };
    // 每一步右边写是谁做：你来，还是自动。做完了换成做完的钟点
    const acts = (m) => `<ol class="c-acts3">${m.acts.map((t, i) => `<li><b>${i + 1}</b><span>${t}</span><span class="mono" data-who="${S.T[m.lang].actsWho[i]}"></span></li>`).join('')}</ol>`;
    const mark = (m) => rows[m.step].querySelectorAll('.c-acts3 li').forEach((li, i) => { const e = li.lastElementChild; li.classList.toggle('on', i <= m.act); li.classList.toggle('ok', i < m.act); text(e, i < m.act ? m.ticks?.[i] || '' : e.dataset.who); });
    el.addEventListener('click', (e) => { const b = e.target.closest('[data-do]'); if (b && el.contains(b)) act(b.dataset.do, b); });

    const open = () => {
      S.play(el, [{ clipPath: 'inset(-60px -60px 100% -60px)' }, { clipPath: 'inset(-60px -60px -60px -60px)' }], 340);
      [...ban.querySelectorAll('.c-four > span > b')].forEach((x, i) => S.play(x, [{ transform: 'translateY(-102%)' }, { transform: 'none' }], 460, { delay: 60 + i * 50 }));
      rows.slice(0, 5).forEach((li, i) => { S.play(li.querySelector('.hd'), [{ opacity: 0, transform: 'translateX(-10px)' }, { opacity: 1, transform: 'none' }], 300, { delay: 80 + i * 45 }); S.play(li.querySelector('.tick'), [{ transform: 'scaleX(0)' }, {}], 240, { delay: 80 + i * 45 }); });
    };
    const close = () => S.play(el, [{ clipPath: 'inset(-60px -60px -60px -60px)', opacity: 1 }, { clipPath: 'inset(-60px -60px 100% -60px)', opacity: 1 }], 160, { ease: S.IN, fill: 'forwards' });
    return { el, set, open, close };
  };

  /* ---------- 外屏的亮度提示：只用外屏时按亮度键才出现。和面板里外屏那一块是同一个样子，线从上面下来，拐弯 ---------- */
  S.hudView = () => {
    const el = H('<div class="shell hud" role="status"><i class="seg"></i><div class="cap2"><span class="nm"></span><span class="num"></span><span class="kd"></span></div><div class="c-track"><i class="bar3"></i><i class="th"></i></div></div>'), $ = (q) => el.querySelector(q);
    // m：{ lang, name, label, value, bad }。value 是写完以后外屏真实的数；没有就是读不到
    const set = (m) => {
      speak(el, m.lang); text($('.nm'), m.name); text($('.kd'), m.label); const none = m.value == null; el.classList.toggle('off', none); el.classList.toggle('bad', !!m.bad);
      if (none) $('.num').textContent = '—'; else { $('.num').innerHTML = `${m.value}<small>${S.unitOf(el)}</small>`; el.style.setProperty('--v', m.value / 100); }
    };
    const open = () => S.play(el, [{ clipPath: 'inset(-60px -60px 100% -60px)' }, { clipPath: 'inset(-60px -60px -60px -60px)' }], 180);
    const close = () => S.play(el, [{ opacity: 1 }, { opacity: 0 }], 200, { fill: 'forwards' });
    // 到头了还在按：手柄往外顶一下，让人知道按键收到了，只是不能再多
    const nudge = (d) => S.play($('.th'), [{ transform: 'none' }, { transform: `translateX(${d * 5}px)`, offset: 0.35 }, { transform: 'none' }], 220);
    return { el, set, open, close, nudge };
  };

  /* ---------- 右键菜单 ---------- */
  S.menuView = (act) => {
    const el = H('<div class="shell mn" role="menu" tabindex="-1"></div>');
    const set = (items, lang) => {
      speak(el, lang);
      const h = items.map((x) => {
        if (x === '-') return '<hr>'; const role = x.pick !== undefined ? 'menuitemradio' : x.on !== undefined ? 'menuitemcheckbox' : 'menuitem', on = x.pick ?? x.on;
        return `<button role="${role}" ${on === undefined ? '' : `aria-checked="${on}"`} ${x.sub ? `aria-haspopup="menu" aria-expanded="${!!x.open}"` : ''} ${x.off ? 'aria-disabled="true"' : ''} ${x.lang ? `lang="${x.lang}"` : ''} ${x.l ? `data-l="${x.l}"` : ''} class="${x.first ? 'first' : ''} ${x.open ? 'on' : ''}" data-do="${x.do}" tabindex="-1">${x.label}<em aria-hidden="true">${x.sub ? '›' : on ? '✓' : ''}</em></button>`;
      }).join('');
      if (el.dataset.h !== h) { const f = el.contains(document.activeElement) ? document.activeElement.dataset.do : ''; el.dataset.h = h; el.innerHTML = h; if (f) el.querySelector(`[data-do="${f}"]`)?.focus(); }
    };
    el.addEventListener('click', (e) => { const b = e.target.closest('[data-do]'); if (b && b.getAttribute('aria-disabled') !== 'true') act(b.dataset.do, b); });
    el.addEventListener('keydown', (e) => {
      const a = [...el.querySelectorAll('button:not([aria-disabled="true"])')], i = a.indexOf(document.activeElement); // 现在不能用的，方向键跳过去
      if (e.key === 'ArrowDown') a[(i + 1) % a.length].focus(); else if (e.key === 'ArrowUp') a[(i - 1 + a.length) % a.length].focus();
      else if (e.key === 'Home') a[0].focus(); else if (e.key === 'End') a[a.length - 1].focus(); else return; e.preventDefault(); e.stopPropagation();
    });
    const open = () => S.play(el, [{ clipPath: 'inset(100% -60px -60px -60px)' }, { clipPath: 'inset(-60px -60px -60px -60px)' }], 160);
    const close = () => S.play(el, [{ opacity: 1 }, { opacity: 0 }], 90, { fill: 'forwards' });
    return { el, set, open, close, focus: (last) => { const a = el.querySelectorAll('button'); a[last ? a.length - 1 : 0]?.focus(); } };
  };

  /* ---------- 托盘图标：线走下来，拐弯，停在方块上 ---------- */
  const ic = (d, x = '') => `<svg viewBox="0 0 16 16" shape-rendering="crispEdges" aria-hidden="true"><path fill="currentColor" d="${d}"/>${x}</svg>`;
  const box = (x, y, fill) => `<path fill="${fill}" stroke="currentColor" d="M${x + 0.5} ${y + 0.5}h5v5h-5z"/>`;
  S.icon = (key, pct = 0) => {
    // 修复中：走过的一段粗，剩下的一段是一根细线，连着不断
    if (key === 'run') { const n = Math.min(4, 1 + Math.floor(pct / 25)); return ic(['M3 1h2v4H3zM3 5h1v9H3zM4 13h11v1H4z', 'M3 1h2v9H3zM3 10h1v4H3zM4 13h11v1H4z', 'M3 1h2v13H3zM5 13h10v1H5z', 'M3 1h2v13H3zM5 12h5v2H5zM10 13h5v1h-5z'][n - 1]); }
    return {
      ok: ic('M3 1h2v13H3zM5 12h4v2H5zM9 10h6v6H9z'),
      act: ic('M3 1h2v2H3zM3 11h2v3H3zM5 12h4v2H5zM9 10h6v6H9z', box(1, 4, '#f4a000')),
      fail: ic('M3 1h2v2H3zM3 12h2v2H3zM5 12h4v2H5zM9 10h6v6H9z', '<path fill="#ff514d" shape-rendering="auto" d="M0 5.200L1.700 3.500L4 5.800L6.300 3.500L8 5.200L5.700 7.500L8 9.800L6.300 11.500L4 9.200L1.700 11.500L0 9.800L2.300 7.500z"/>'),
      off: ic('M3 1h2v2H3zM3 13h2v1H3zM7 13h2v1H7zM11 13h2v1h-2z', box(1, 4, 'none')),
      calm: ic('M3 1h2v13H3zM5 12h4v2H5z', box(9, 10, 'none')),
      done: ic('M3 1h2v13H3zM5 12h4v2H5zM9 10h6v6H9z')
    }[key];
  };
})();
