// 自动走查：界面上每个能点的地方都点一遍，外面的事也都让它发生，然后逐条核对"回得去"。
// 用的是同一个状态机和同一份界面内容，所以走查通过，说的就是这个原型本身。
(() => {
  const S = window.SDM, ENDS = ['one', 'dim', 'replug', 'reboot', 'lid', 'multi', 'failed', 'no5k', 'broken', 'turnon', 'gone'];
  // 只影响字面、不影响走不走得通的几项先归成一类：语言、上一次放的是哪一段、停在第几步。修复开始时缺的是什么，修复中要分开，因为退路不一样；这时画面还没变，看画面就知道。自动修复关着时，许可在不在没有区别；
  // 笔记本屏幕没亮、也没说过只亮一台时，"还没问过"和"两块都用"没有区别；没修好的四种（没恢复、中途停了、不到 5K60、自动修了太多次）按钮一样，盖子和别的显示器也一样，差别在画面那一项里
  const RES = { broken: 'failed', no5k: 'failed', limit: 'failed', lid: 'multi' };
  const was = (a) => (a.run && !a.other && a.pic !== 'ok' ? 'low' : 'lost');
  const norm = (a) => { if (a.noHdr !== (a.hdr === 'off')) throw new Error('HDR 关着和"自己关的"对不上'); if (a.run && !a.other && a.was !== was(a)) throw new Error('修复开始时缺的，和画面对不上'); return { ...a, lang: 'zh', guard: true, perm: a.perm || !a.auto, next: 'one', last: '', was: was(a), step: 1, run: a.run ? 'one' : '', only: a.only === 'both' && !a.both && !a.pair && a.busy !== 'only' ? '' : a.only, res: RES[a.res] || a.res, ext: '', note: '' }; };
  // 一种局面压成一个数，几千万种也放得下，也能从这个数还原回来
  const TRIED = [[], ['repair'], ['replug'], ['reboot'], ['repair', 'replug'], ['reboot', 'repair'], ['reboot', 'replug'], ['reboot', 'repair', 'replug']], T0 = new Map(TRIED.map((t, i) => [t.join(), i]));
  const F = Object.entries({ app: ['on', 'off'], cable: ['in', 'half', 'out', 'dark'], pair: [false, true], both: [false, true], only: ['', 'one', 'both'], pic: ['ok', 'low', 'soft', 'mode'], hdr: ['on', 'off', 'lost'], keys: ['on', 'off', 'dead'], lum: [true, false], auto: [true, false], perm: [true, false], run: ['', 'one'], other: [false, true], stuck: [false, true], ending: ['', 'stop', 'soft'], res: ['', 'replug', 'reboot', 'failed', 'multi', 'cut', 'turnon'], blind: [false, true], calm: [false, true], busy: ['', 'boot', 'check', 'keys', 'hdr', 'find', 'lum', 'only', 'restart', 'bye'], miss: ['', 'find', 'found', 'keys', 'lum', 'only', 'uac', 'hdr', 'quick', 'soft', 'nopic', 'boot'], fresh: [false, true], gone: [false, true], leave: [false, true], panel: [false, true], row: ['', 'pc', 'cable', 'pic', 'hdr', 'keys'], ask: ['', 'repair', 'reboot', 'quit', 'stop', 'soft'], at: ['panel', 'win'], why: [false, true], menu: [0, 1, 2], win: [false, true], uac: ['', 'repair', 'auto'], start: [false, true] }).map(([k, v]) => [k, new Map(v.map((x, i) => [x, i])), v.length, v]);
  const key = (a) => { let n = T0.get(a.tried.join()); for (const [k, m, l] of F) { const i = m.get(a[k]); if (i === undefined) throw new Error(`没有列出：${k}=${a[k]}`); n = n * l + i; } return n * 4 + (a.ext ? 1 : 0) + (a.note ? 2 : 0); };
  const back = (n) => { const a = { ...S.app0 }; n = Math.floor(n / 4); for (let i = F.length - 1; i >= 0; i--) { const [k, , l, v] = F[i]; a[k] = v[n % l]; n = Math.floor(n / l); } a.tried = TRIED[n]; a.noHdr = a.hdr === 'off'; a.was = was(a); return a; };
  S.walkKey = key; S.walkBack = back; S.walkNorm = norm;
  // 会自己发生的，和外面会发生的。修复的每一种结局都走一遍
  S.happen = (a) => {
    const out = [];
    S.soon(a).forEach((e) => { if (e === 'on:run' && !a.other) ENDS.forEach((n) => out.push([e, S.step({ ...a, run: n }, e)])); else if (e === 'on:check' || e === 'on:boot') ['one', 'failed'].forEach((n) => out.push([e, S.step({ ...a, next: n }, e)])); else out.push([e, S.step(a, e)]); });
    for (const w in S.world) if (S.world[w](a)) out.push([w, S.step(a, w)]);
    return out;
  };
  const layers = (a) => a.panel || a.menu || a.win || a.ext || a.start || a.uac, NEED = ['act', 'fail'], FIX = ['ask:repair', 'ask:reboot', 'repair:go', 'reboot:go', 'ask:stop'], SWITCH = ['auto', 'keys', 'guard', 'only'], val = (a, d) => (d === 'only' ? a.only === 'one' : a[d]);
  // 走查的核心：一种局面能点什么、会发生什么、每条规矩成不成立
  S.walker = () => {
    const memo = new Map(), same = new Map(), r = { esc: 0, err: '' };
    const see = (a) => { const k = key(a); let v = memo.get(k); if (!v) { const m = S.moves(a), t = m.join(); v = same.get(t); if (!v) same.set(t, v = m); if (memo.size > 2e6) memo.clear(); /* 只是缓存，丢了可以再算 */ memo.set(k, v); } return v; };
    const open = (a) => { let b = a, n = 0; while (!b.panel && n < 5) { const d = b.uac ? 'uac:no' : b.app === 'off' ? (b.start ? 'start' : 'start:menu') : 'icon'; if (!see(b).includes(d)) return null; b = S.step(b, d); n++; } return b.panel ? b : null; };
    const plainPanel = (a) => { let b = open(a); if (!b) return null; while (b.ask || b.row) b = S.step(b, 'esc'); return b.menu || b.start ? open(S.step(b, 'away')) : b; };
    // 每条返回能不能成立。h 是接下来会自己发生的事
    const RULES = [
      (a) => { let b = a, n = 0; while (layers(b) && n < 12) { const m = see(b), d = ['uac:no', 'ask:no', 'ext:close', 'win:close', 'away'].find((x) => m.includes(x)); if (!d) return false; b = S.step(b, d); n++; } return !layers(b); },
      (a) => !!open(a),
      // 外屏没有画面的时候修不了，"继续修"就是让 Windows 重新找一次
      (a) => { if (a.run || !NEED.includes(S.tone(a))) return true; const fix = (x) => FIX.includes(x) || (a.cable !== 'in' && x === 'find'), b = plainPanel(a), v = see(b); if (!v.includes('accept') || !v.some(fix)) return false; const c = S.step(b, 'accept'); return !NEED.includes(S.tone(c)) && see(open(c)).some(fix); },
      (a) => see(a).every((d) => { if (d === 'hdr') { const b = S.step(S.step(a, d), 'on:hdr'); return b.hdr !== a.hdr && see(b).includes(d) && S.step(S.step(b, d), 'on:hdr').hdr === a.hdr; } if (!SWITCH.includes(d) || (d === 'keys' && a.keys === 'dead')) return true; const b = S.step(a, d); return val(b, d) !== val(a, d) && see(b).includes(d) && val(S.step(b, d), d) === val(a, d); }),
      (a) => { let b = a, n = 0; while (layers(b) && n < 12) { b = S.step(b, 'esc'); n++; } r.esc = Math.max(r.esc, n); return !layers(b); },
      (a) => a.app !== 'off' || !!open(a),
      (a) => { const k = S.kind(a); return !['replug', 'reboot'].includes(k) || !a.tried.includes(k); },
      (a, h) => (a.app === 'on' || !(a.run || a.busy || a.uac || h.some(([, b]) => b.app === 'off' && (b.run || b.busy || b.note)))) && (!a.run || a.other || a.cable === 'in'),
      (a) => { if (!a.run || a.other || a.ending) return true; const b = plainPanel(a); return a.stuck ? S.tone(a) === 'act' && see(b).includes('ask:stop') : see(S.step(b, 'win:open')).some((x) => x === 'win:stop' || x === 'win:soft'); },
      (a, h) => !(a.calm || ['soft', 'mode'].includes(a.pic)) || a.run || !h.some(([, b]) => b.run && !b.other),
      (a, h) => a.hdr !== 'off' || !h.some(([e, b]) => b.hdr === 'on' && e !== 'on:hdr' && e !== 'world:hdron'),
      (a) => { if (!a.win) return true; const w = S.winModel(a); return w.kind !== 'done' || (a.cable === 'in' && a.pic === 'ok' && a.hdr !== 'lost' && !a.res && (a.lum || a.hdr === 'on')); }
    ];
    // 每种局面试两遍：桌面干净时，以及开着 Windows 自己的窗口、又弹着通知时
    const check = (a, h, hit) => { if (a.busy === 'restart') return; (a.app === 'on' ? [a, { ...a, ext: 'settings', note: 'failed' }] : [a]).forEach((b, i) => RULES.forEach((f, j) => { if (i && j > 6) return; let ok; try { ok = f(b, h); } catch (e) { ok = false; r.err = r.err || String(e && e.stack); } if (!ok) hit(j, b); })); };
    const next = (a, m, h, add) => { for (const d of m) add(S.step(a, d)); for (const x of h) add(x[1]); let n = m.length; if (a.app === 'on' && !a.uac && a.busy !== 'restart') for (const t of ['failed', 'back']) { n++; add(S.step({ ...a, note: t }, 'note:open')); } return n; };
    return { r, see, check, next, rules: RULES.length };
  };
  // 外屏没回来就是没有画面，算一件；Windows 重启让修复停了，也只算“中途停了”那一件
  S.odd = (a) => (a.cable !== 'in') + (a.both || a.pair) + (a.pic !== 'ok') + (a.keys !== 'on') + !a.lum + !(a.auto && a.perm) + a.leave + a.stuck + a.other + a.blind + !!a.ending + !['', 'nopic', 'boot'].includes(a.miss);
  // most：外面同时出几件状况。不写就是全部组合
  S.walk = function* ({ chunk = 400, most = 99 } = {}) {
    const w = S.walker(), seen = Array.from({ length: 61 }, () => new Set()), r = Object.assign(w.r, { states: 0, moves: 0, bad: Array(w.rules).fill(0), eg: [], stuck: [], kinds: {}, pruned: 0 });
    let now = [], next = [], i = 0;
    const add = (a) => { const b = norm(a), k = key(b), s = seen[k % 61]; if (s.has(k)) return; s.add(k); if (S.odd(b) > most) { r.pruned++; return; } next.push(b); };
    add(S.app0);
    while (next.length) {
      now = next; next = [];
      for (const a of now) {
        r.states++; const k = S.kind(a); r.kinds[k] = (r.kinds[k] || 0) + 1; const m = w.see(a), h = S.happen(a);
        w.check(a, h, (j, b) => { r.bad[j]++; if (r.eg.filter((x) => x[0] === j).length < 3) r.eg.push([j, b]); });
        if (!m.length && !h.length) r.stuck.push(a);
        r.moves += w.next(a, m, h, add);
        if (++i % chunk === 0) yield r;
      }
    }
    r.done = true; return r;
  };
  S.walked = 23497283; // 全部组合的那一遍，是第 30 版跑的。用 S.walkAll() 可以重跑
  S.walkAll = (opt) => { const g = S.walk(opt); let s; const t = performance.now(); do s = g.next(); while (!s.done); s.value.ms = Math.round(performance.now() - t); return s.value; };
})();
