// 三个方向共用的文案、状态、滑块和抖点。没有外部依赖，双击 HTML 就能打开。
(() => {
  // 三个数，各记各的，从不互相抄：外屏的 SDR 内容亮度（HDR 开着）、外屏的背光亮度（HDR 关着）、内屏的亮度
  const S = (window.SDM = { level: { sdr: 62, back: 45, lap: 70 }, views: new Set(), dir: {} });
  Object.defineProperty(S, 'brightness', { get: () => S.level.sdr }); // 三个方向的草稿只有这一个数

  S.html = (s) => { const t = document.createElement('template'); t.innerHTML = s.trim(); return t.content.firstElementChild; };
  S.nits = (v) => 80 + 4 * v; // 与 StudioDisplayHid.ps1 的换算一致：0% = 80 尼特，每 1% = 4 尼特

  /* ---------- 面板的五种状态 ---------- */
  S.states = {
    ok: {
      name: '一切正常', four: '一切正常', tone: 'none',
      line: '5K60，HDR 已开启，亮度键正常。',
      bright: { on: true, label: 'SDR 内容亮度', sdr: true, note: 'HDR 开着，调的是普通窗口的亮度，不是背光。' },
      cable: '已连接', picture: '5120 × 2880', hz: '60 Hz', hdr: 'on', keys: true, guard: true
    },
    repairing: {
      name: '正在修复', four: '正在修复', tone: 'run',
      line: '正在等 Windows 认出 HDR。', pct: 41, stage: '等 Windows 认出 HDR', meta: '第 1 轮 · 47 / 90 秒',
      desc: '每轮最多等 90 秒。不用操作，也先别拔线。',
      bright: { on: false, label: '亮度', note: '修好后恢复调节。' },
      cable: '已连接', picture: '5120 × 2880', hz: '60 Hz', hdr: 'wait', keys: null, guard: true
    },
    replug: {
      name: '需要重新插拔', four: '拔线重插', tone: 'act',
      line: '5K60 正常，HDR 暂时开不了。',
      title: '拔下雷雳线，再插回去', desc: '5K60 还能正常用，只是 HDR 暂时开不了。插好后会自动再查一次；还不行，就重启 Windows。',
      primary: '再查一次', secondary: '为什么要重插',
      bright: { on: true, label: '硬件亮度', sdr: false, note: 'HDR 关着，调的是显示器背光。' },
      cable: '已连接', picture: '5120 × 2880', hz: '60 Hz', hdr: 'off', keys: true, guard: true
    },
    nodisplay: {
      name: '显示器未连接', four: '尚未连接', tone: 'none',
      line: '没有检测到 Studio Display XDR。',
      title: '没有检测到显示器', desc: '接上雷雳线后会自动识别，不用重开这个程序。',
      secondary: '打开显示设置',
      bright: { on: false, label: '亮度', note: '接上显示器后可以调节。' },
      cable: '未连接', picture: '—', hz: '', hdr: 'none', keys: null, guard: true
    },
    stopped: {
      name: '亮度服务已停止', four: '服务已停', tone: 'calm',
      line: '亮度键暂时不起作用。',
      title: '亮度键暂时不起作用', desc: '键盘亮度键和系统亮度不会同步到这台显示器。下面的滑块仍然能用。',
      primary: '启动亮度服务',
      bright: { on: true, label: 'SDR 内容亮度', sdr: true, note: 'HDR 开着，调的是普通窗口的亮度，不是背光。' },
      cable: '已连接', picture: '5120 × 2880', hz: '60 Hz', hdr: 'on', keys: false, guard: true
    }
  };
  S.hdrText = { on: '已开启', off: '暂时不可用', wait: '等待中', none: '—' };

  S.steps = ['检查', '重新接通', '等待 HDR', '恢复设置', '最后核对'];

  /* ---------- 说明 ---------- */
  S.explain = {
    on: {
      name: 'HDR 已开启', state: 'ok', title: 'HDR 开着时，滑块调的是普通窗口有多亮。',
      body: '这是 Windows 的“SDR 内容亮度”。它不改变显示器背光，也不影响 HDR 视频。',
      facts: () => [['现在', S.nits(S.brightness) + ' 尼特'], ['截图时', '降到 240 尼特'], ['画面', '5120 × 2880'], ['刷新率', '60 Hz']]
    },
    off: {
      name: 'HDR 不可用', state: 'replug', title: 'Windows 没有从这次连接里认出 HDR。',
      body: '重新插拔雷雳线，会让 Windows 重新识别显示器。在那之前，5K60 和亮度都正常，滑块调的是显示器背光。',
      facts: () => [['HDR', '暂时不可用'], ['亮度', '显示器背光'], ['画面', '5120 × 2880'], ['刷新率', '60 Hz']]
    }
  };

  /* ---------- 亮度滑块：三个方向共用一套行为 ---------- */
  const level = (v) => Math.max(0, Math.min(100, Math.round(v)));
  S.setLevel = (k, v) => { S.level[k] = level(v); S.views.forEach((f) => f()); };
  S.setBrightness = (v) => S.setLevel('sdr', v);
  S.watch = (el, f) => { let seen = false; const g = () => { if (el.isConnected) seen = true; else if (seen) { S.views.delete(g); return; } f(); }; S.views.add(g); f(); };
  // handle：按住它起拖时不跳；点轨道别处，才移到指针的位置
  // off：现在不能调；拖到一半按 Esc，回到起拖前的亮度
  // of：现在调的是三个数里的哪一个
  S.slider = (el, { handle, off: dead = () => false, of = () => 'sdr' }) => {
    const get = () => S.level[of()], set = (v) => S.setLevel(of(), v);
    let off = 0, pad = 8, from = 0;
    const val = (e) => { const r = el.getBoundingClientRect(), k = r.width / el.offsetWidth; return ((e.clientX - r.left) / k - pad) / (el.offsetWidth - pad * 2) * 100; };
    el.addEventListener('pointerdown', (e) => {
      if (dead() || e.button) return;
      const h = el.querySelector(handle), r = h.getBoundingClientRect(); from = get();
      pad = h.offsetWidth / 2; off = e.clientX >= r.left && e.clientX <= r.right ? get() - val(e) : 0;
      el.setPointerCapture(e.pointerId); el.classList.add('drag'); set(val(e) + off);
    });
    el.addEventListener('pointermove', (e) => { if (el.hasPointerCapture(e.pointerId) && el.classList.contains('drag')) set(val(e) + off); });
    const end = () => el.classList.remove('drag'); el.addEventListener('pointerup', end); el.addEventListener('pointercancel', end);
    el.addEventListener('wheel', (e) => { if (dead()) return; e.preventDefault(); set(get() + (e.deltaY < 0 ? 5 : -5)); }, { passive: false });
    el.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && el.classList.contains('drag')) { end(); set(from); e.stopPropagation(); e.preventDefault(); return; }
      if (dead()) return;
      const d = { ArrowRight: 5, ArrowUp: 5, ArrowLeft: -5, ArrowDown: -5, PageUp: 10, PageDown: -10 }[e.key];
      if (d) set(get() + (e.shiftKey ? Math.sign(d) : d));
      else if (e.key === 'Home') set(0); else if (e.key === 'End') set(100); else return;
      e.preventDefault();
    });
    const paint = () => { const v = get(); el.setAttribute('aria-valuenow', v); el.setAttribute('aria-valuetext', el.dataset.none || v + S.unitOf(el)); el.style.setProperty('--v', v / 100); };
    S.watch(el, paint); return paint;
  };
  S.sliderAttrs = (label) => `role="slider" tabindex="0" aria-label="${label}" aria-valuemin="0" aria-valuemax="100"`;

  /* ---------- 抖点：8×8 有序抖动，一次画完，不留动画 ---------- */
  const B = [0,32,8,40,2,34,10,42,48,16,56,24,50,18,58,26,12,44,4,36,14,46,6,38,60,28,52,20,62,30,54,22,3,35,11,43,1,33,9,41,51,19,59,27,49,17,57,25,15,47,7,39,13,45,5,37,63,31,55,23,61,29,53,21];
  const bayer = (x, y) => (B[(y & 7) * 8 + (x & 7)] + 0.5) / 64;
  const hash = (x, y) => { const n = Math.sin(x * 127.1 + y * 311.7) * 43758.5453; return n - Math.floor(n); };
  S.bayer = bayer; S.hash = hash;
  const rgb = (h) => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
  const INK = { light: rgb('#1d2b38'), dark: rgb('#001122') }, PAPER = { light: rgb('#f8f7f5'), dark: rgb('#dcdad5') };
  const SUN = [rgb('#f4df3b'), rgb('#f4a000'), rgb('#ff514d')];

  // 一幅图：落日和水面。点的疏密是亮度，颜色是 HDR，显影到哪里是修复进度。
  S.paint = (cv, { b = 0.62, hdr = false, hue = 1, reveal = 1, seed = 0, blank = false, dark = false, frame = false }) => {
    const c = cv.width, r = cv.height, g = cv.getContext('2d'), im = g.createImageData(c, r), t = dark ? 'dark' : 'light';
    const hz = Math.round(r * 0.68), sx = c / 2, sy = r * 0.47, R = r * 0.25, gain = 0.2 + 1.3 * b, far = hdr ? hue * Math.hypot(c / 2, r) * 1.12 : 0;
    for (let y = 0; y < r; y++) for (let x = 0; x < c; x++) {
      const i = (y * c + x) * 4, d = Math.hypot(x + 0.5 - sx, y + 0.5 - sy), th = bayer(x, y);
      let col = null;
      if (blank) {
        const near = Math.pow(y / r, 7) * 0.32; // 没有信号：只剩底部几粒散点
        if (hash(x, y) < near) col = dark ? PAPER.dark : INK.light;
      } else {
        const front = 1 - y / r, shown = reveal >= 1 || front < reveal - 0.1 || hash(x + seed * 13, y + seed * 7) < (reveal + 0.1 - front) / 0.2;
        if (shown) {
          let L, sun = -1;
          if (y < hz) {
            L = 0.1 + 0.34 * Math.pow(y / hz, 1.8) + 0.6 * Math.exp(-(d * d) / (2 * (R * 1.5) ** 2));
            if (d < R) { L = 1.1; sun = (d / R) * 1.5 + (y - sy) / (R * 3); }
            else if (d < R * 1.9 && hdr) sun = 1.4 + (d - R) / (R * 0.9);
          } else {
            const k = (y - hz) / (r - hz), w = R * (0.5 + 1.25 * k), wave = Math.sin(y * 2.4 + Math.sin(x * 0.3 + y) * 1.2) * 0.5 + 0.5;
            const m = Math.exp(-((x - sx) ** 2) / (2 * w * w));
            L = 0.24 - 0.12 * k + m * (0.12 + 0.8 * wave);
            if (hdr && m > 0.3 && wave > 0.52) sun = 1.1 + (1 - m) * 1.6;
          }
          const lit = L * gain > th;
          col = lit ? (dark ? PAPER.dark : null) : dark ? null : INK.light;
          if (hdr && sun >= 0 && d + th * 14 < far) {
            const lvl = Math.min(2, Math.max(0, Math.floor(sun + th)));
            const inside = y < hz && d < R;
            if (inside || (lit && sun + th * 0.9 < 2.75)) col = SUN[lvl];
          }
        }
      }
      if (frame && (y === 0 || y === r - 1 || x === 0 || x === c - 1) && (x + y) % 4 < 2) col = dark ? PAPER.dark : INK.light;
      if (col) { im.data[i] = col[0]; im.data[i + 1] = col[1]; im.data[i + 2] = col[2]; im.data[i + 3] = 255; }
    }
    g.putImageData(im, 0, 0);
  };

  // 从密到疏的滑轨
  S.paintRamp = (cv, dark, dim) => {
    const c = cv.width, r = cv.height, g = cv.getContext('2d'), im = g.createImageData(c, r), ink = dark ? PAPER.dark : INK.light;
    for (let y = 0; y < r; y++) for (let x = 0; x < c; x++) {
      const v = 0.04 + 0.92 * (x / (c - 1)), on = dark ? v > bayer(x, y) : v < bayer(x, y);
      if (on) { const i = (y * c + x) * 4; im.data[i] = ink[0]; im.data[i + 1] = ink[1]; im.data[i + 2] = ink[2]; im.data[i + 3] = dim ? 90 : 255; }
    }
    g.putImageData(im, 0, 0);
  };

  // 像素小图：插头和接口。gap = 拔开的格数
  S.paintPlug = (cv, gap) => {
    const g = cv.getContext('2d'); g.clearRect(0, 0, cv.width, cv.height); g.fillStyle = '#001122';
    const box = (x, y, w, h) => g.fillRect(x, y, w, h), hole = (x, y, w, h) => g.clearRect(x, y, w, h);
    box(cv.width - 9, 0, 9, 18); hole(cv.width - 9, 6, 5, 6);            // 接口
    const px = cv.width - 9 - gap;                                        // 插头前端
    box(px - 4 + (gap ? 0 : 4), 7, 5, 4); box(px - 13, 4, 10, 10); hole(px - 11, 7, 1, 4); hole(px - 9, 7, 1, 4); box(0, 8, px - 13, 2);
  };

  /* ---------- 展示用的任务栏 ---------- */
  S.desk = (panel, icon, theme) => {
    const d = S.html(`<div class="desk t-${theme}"></div>`);
    d.append(panel, S.html(`<div class="bar"><span class="ti ph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor"><path d="M4 10l4-4 4 4"/></svg></span><span class="ti me" title="Studio Display XDR">${icon}</span><span class="ti ph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor"><path d="M2 6.5c3.5-3 8.500-3 12 0M4.500 9c2-1.700 5-1.700 7 0"/><circle cx="8" cy="11.500" r=".8" fill="currentColor"/></svg></span><span class="ti ph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor"><path d="M2.500 6.500v3h2l3 2.500V4l-3 2.500zM10.500 6c1 1 1 3 0 4"/></svg></span><span class="ck">14:02<br>2026/12/30</span></div>`));
    return d;
  };
  S.isDark = (el) => !!el.closest('.t-dark');
})();
