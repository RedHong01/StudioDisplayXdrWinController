// 修复过程。每一步的先后和秒数取自这台电脑上的真实修复记录；百分比由界面按步骤算；文案在 lang.js。
(() => {
  const S = window.SDM;

  // 阶段：[第几步, 百分比从, 到, 通常几秒, 走法]。到点之前线和数字慢慢往前，但不会超过"到"
  const G = {
    check: [0, 2, 8, 5], driver: [0, 2, 8, 20], target: [0, 8, 12, 4], backup: [0, 12, 26, 20],
    link: [1, 26, 60, 50], usb: [3, 82, 94, 120],
    wait: [2, 60, 70, 90, 'line'], again: [2, 70, 77, 50], wait2: [2, 77, 82, 90, 'line'], probe: [2, 76, 80, 5],
    apply: [3, 82, 94, 12], keys: [3, 82, 94, 12], undo: [3, 82, 94, 23],
    verify: [4, 95, 99, 7]
  };
  S.stages = G; const DARK = ['backup', 'link', 'again']; // 接下来或者正在黑屏的几步，说明后面要讲空格
  // 结局：[线断在第几步, 颜色, 主按钮, 次按钮]。每种结局都有一个能往下走的按钮，和一个能放下它的按钮。plain：写成链接，不抢"动手"的风头
  const again = ['repairAgain', 'win:repair'], fine = ['accept', 'accept'], close = ['close', 'win:close'], later = [...again, 'plain'], fix = ['repair', 'win:repair'], set = ['settings', 'settings'];
  const END = {
    done: [5, 'done', close], replug: [2, 'act', later, fine], reboot: [2, 'act', ['reboot', 'win:reboot'], fine],
    failed: [2, 'fail', again, fine], failed2: [2, 'fail', fine, later], failed3: [4, 'fail', fine, later], failedLum: [3, 'fail', fine, later], no5k: [4, 'fail', again, fine], broken: [1, 'fail', again, fine], lid: [2, 'act', again, fine], multi: [0, 'act', again, fine],
    turnon: [3, 'act', set, fine], limit: [1, 'fail', again, fine], gone: [1, 'fail', ['find', 'find'], fine], noLumOff: [3, 'calm', fine, later],
    lost: [2, 'act', fix, fine], low: [1, 'act', fix, fine], mode: [1, 'calm', set, [...fix, 'plain']], dark: [1, 'off', ['only', 'only:go'], ['both', 'only:both']], soft: [1, 'calm', ['back5k', 'win:repair']], softBad: [2, 'off', ['find', 'find'], close], cut: [1, 'off', close], away: [2, 'off', close], look: [1, 'calm', close], unread: [1, 'calm', ['tryAgain', 'look'], close], halt: [1, 'calm', again, fine]
  };
  S.ends = END;

  // 一次修复：[真实秒数, 阶段, 前一步的小结]，最后一项是结局。low：开始时连 5K60 也没有
  const R = {
    one: { speed: 8, end: 'done', keys: [[0, 'check'], [5, 'target'], [8, 'backup'], [29, 'link', ['backup']], [76, 'wait', ['took', 1, 47]], [76.6, 'apply', ['found', 1]], [88, 'verify', ['hdr']], [95, '', ['all']]] },
    two: { speed: 14, end: 'done', keys: [[0, 'check'], [5, 'target'], [9, 'backup'], [29, 'link', ['backup']], [81, 'wait', ['took', 1, 52]], [175, 'again'], [224, 'wait2'], [224.6, 'apply', ['found', 2]], [236, 'verify', ['hdr']], [244, '', ['all']]] },
    replug: { speed: 9, end: 'replug', low: true, keys: [[0, 'check'], [4, 'target'], [8, 'link', ['bad']], [62, 'keys', ['back', 54]], [71, 'verify', ['keys']], [77, '']] },
    reboot: { speed: 14, end: 'reboot', keys: [[0, 'check'], [10, 'link', ['bad']], [56, 'probe', ['back', 46]], [61, 'usb'], [180, 'keys'], [186, 'verify', ['keys']], [194, '']] }, // 秒数是真实的，先后按新脚本：先看 HDR，再恢复 USB 控制
    failed: { speed: 16, end: 'failed', keys: [[0, 'check'], [8, 'target'], [12, 'backup'], [32, 'link', ['backup']], [83, 'wait', ['took', 1, 51]], [176, 'again'], [226, 'wait2'], [317, 'undo'], [340, 'verify'], [347, '']] },
    no5k: { speed: 16, end: 'no5k', low: true, keys: [[0, 'check'], [8, 'target'], [12, 'backup'], [32, 'link', ['bad']], [83, 'again'], [134, 'keys'], [146, 'verify', ['keys']], [153, '']] }, // 这一种没有真实记录，秒数借用别的几次，只在上面的桌面里出现
    halt: { speed: 16, end: 'halt', keys: [[0, 'check'], [8, 'target'], [12, 'backup'], [32, 'link', ['backup']], [83, 'wait', ['took', 1, 51]], [176, 'again'], [226, 'wait2'], [317, 'undo'], [340, 'verify'], [347, '']] }, // 你自己结束的：只用它的时间，停在结束的那一步
    lid: { speed: 24, end: 'lid', guess: true, keys: [[0, 'check'], [8, 'target'], [12, 'backup'], [32, 'link', ['backup']], [83, 'wait', ['took', 1, 51]], [176, 'again'], [226, 'wait2'], [317, 'undo'], [340, 'verify'], [347, '']] }, // 盖子合着：第二轮少一步，走法和 failed 一样
    multi: { speed: 4, end: 'multi', guess: true, keys: [[0, 'check'], [4, 'target'], [10, '']] }, // guess：没有真实记录，秒数是估计的
    broken: { speed: 9, end: 'broken', guess: true, keys: [[0, 'check'], [5, 'target'], [8, 'backup'], [29, 'link', ['backup']], [58, '']] },
    turnon: { speed: 14, end: 'turnon', guess: true, keys: [[0, 'check'], [5, 'target'], [8, 'backup'], [29, 'link', ['backup']], [76, 'wait', ['took', 1, 47]], [76.6, 'apply', ['found', 1]], [136, 'verify', ['shut']], [143, '']] }, // HDR 认出来了，却打不开
    gone: { speed: 9, end: 'gone', guess: true, keys: [[0, 'check'], [5, 'target'], [8, 'backup'], [29, 'link', ['backup']], [89, '']] } // 重新接通以后，外屏没有回来
  };
  R.dim = { ...R.one }; // 画面和 HDR 都好了，只有显示器背光还读不到
  const MIN = 700; // 再短的阶段也停一会，不然看不清
  Object.values(R).forEach((r) => {
    let x = 0; r.beats = r.keys.map(([at, g, sum], i) => { const n = r.keys[i + 1], real = n ? n[0] - at : 0, b = { at, g, sum, real, from: x, d: n ? Math.max(MIN, real * 1000 / r.speed) : 0 }; x += b.d; return b; });
    r.len = x; r.real = r.keys[r.keys.length - 1][0];
  });
  S.runs = R;

  const T0 = 14 * 3600 + 131, two = (n) => String(n).padStart(2, '0');
  // 前一步的小结。how 说明开始时的样子：low 连 5K60 也没有，keysOff 亮度键是自己关的，noHdr HDR 是自己关的
  const sum = (s, how) => {
    if (!s) return ''; const L = S.L().sum, k = s[0];
    if (k === 'bad') return how.low ? (how.noHdr ? L.low : L.bad) : L.noHdr;
    if (k === 'back') return (how.low ? L.back : L.fine)(s[1]);
    if (k === 'keys' && how.keysOff) return ''; if (how.noHdr && (k === 'found' || k === 'hdr')) return k === 'found' ? L.hdrOff : ''; // 自己关了 HDR，就没有等它，也没有打开它
    return typeof L[k] === 'function' ? L[k](...s.slice(1)) : L[k];
  };
  S.T0 = T0;
  S.clock = (s) => `${two(Math.floor(s / 3600) % 24)}:${two(Math.floor(s / 60) % 60)}`;
  S.mmss = (s) => `${Math.floor(s / 60)}:${two(Math.floor(s % 60))}`;
  S.creep = (k) => 1 - Math.exp(-2.2 * k); // 先快后慢，不到头
  S.join = (...t) => t.filter(Boolean).join(S.X[S.lang].join); // 句子接句子：西文中间空一格
  S.gap = (t) => (/[？！。?!.]$/.test(t) ? S.X[S.lang].join : S.L().stop); // 标题后面已经有标点，就不再加句号
  // 每个结果最后都写明下一步是谁的：轮到你，或者不用你动手。自己选的兼容画面和"先这样用"，写怎么回来
  const WHO = { look: 'auto', half: 'auto', ending: 'auto', softing: 'auto', other: 'auto', noLum: 'auto', soft: 'back', lostCalm: 'back', mode: 'back' }; S.whose = (k) => WHO[k] || 'you';
  // 会自动修的时候，才说"没好就接着修"
  S.needText = (k, auto) => { const L = S.L(), [t, d, go, more] = L.need[k]; return [t, d, go ? [L.who[S.whose(k)], S.join(go, auto && more)] : null]; };
  // 读屏念的一整段：标题、现在怎样、下一步
  S.tell = (t, d, go) => t + (d || go ? S.gap(t) : '') + (d || '') + (go ? (d ? S.X[S.lang].join : '') + go[0] + go[1] : '');

  // 走过的步骤：时间和小结
  const past = (r, x, t0, m, how) => { let b, first; for (const k of r.beats) { if (k.from > x) break; const st = k.g ? G[k.g][0] : 5, was = b ? G[b.g][0] : -1; if (st !== was) { if (b) m.sums[was] = sum(k.sum, how); if (k.g) m.times[st] = S.clock(t0 + k.at); first = k; } if (k.g) b = k; } return [b, first]; };
  const links = (...ks) => ks.map(([k, d]) => ({ label: S.L().btn[k], do: d || k }));
  const base = (name) => { const L = S.L(); return { rec: name, lang: S.lang, label: L.win.title, shut: L.win.close, steps: L.steps, times: [], sums: [], act: -1 }; };
  const say = (m) => { m.say = m.word + S.gap(m.word) + S.tell(m.title, m.desc, m.next); if (m.acts) m.acts.forEach((t, i) => { m.say += S.gap(m.say) + S.L().actsWho[i] + S.L().sep + t; }); return m; };
  S.say2 = say;

  // 第 x 毫秒时，窗口该显示什么。t0 是开始时的钟点（秒）
  S.at = (name, x, { t0 = T0, ...how } = {}) => {
    const r = R[name], L = S.L(), m = base(name); how = { low: !!r.low, ...how }; if (x >= r.len) return S.finish(name, { t0, ...how });
    const [b, first] = past(r, x, t0, m, how), g = G[b.g], k = Math.min(1, (x - b.from) / b.d), sec = b.real * k, all = b.at + sec, inStep = all - first.at;
    // 线在这一步里走到哪：等 HDR 有上限，按时间走；其他按通常时长估
    const usual = g[0] === 3 && r.keys.some((q) => q[1] === 'usb') ? 165 : [30, 50, 0, 14, 8][g[0]], held = Math.min(1, Math.max(0, (x - first.from - 480) / 500));
    m.f = held * (g[0] === 2 ? Math.min(0.96, 0.05 + inStep / 240) : 0.94 * S.creep(inStep / usual));
    const s = Math.floor(sec), round = { link: 1, wait: 1, again: 2, wait2: 2 }[b.g], M = L.meta, stage = ['wait', 'apply'].includes(b.g) && how.noHdr ? 'applyOff' : b.g === 'keys' && how.keysOff ? 'keysOff' : b.g;
    // 走过的行写真的读到的，不写平时的值：HDR 没等到，那一行就断着；5K60 没回来，画面那一行也断着
    m.past = { pic: r.end === 'no5k' ? 'low' : 'pic', hdr: how.noHdr ? 'off' : !r.beats.some((q) => q.from <= x && q.g === 'apply') ? 'lost' : r.end === 'turnon' && b.g === 'verify' ? 'still' : 'on' };
    // 修的时候一直有一条退路：只缺 HDR，就结束这次修复；连 5K60 也没有，就先用兼容画面。长按空格是同一件事
    const out = how.low ? 'soft' : 'stop', [title, desc] = L.stage[stage];
    // 百分比只往前：前面几段到过的地方，后面不再低于它
    const pctOf = (q, s1) => q[1] + (q[2] - q[1]) * Math.min(1, q[4] ? s1 / q[3] : S.creep(s1 / q[3])); let pct = pctOf(g, sec); for (const q of r.beats) { if (q === b) break; pct = Math.max(pct, pctOf(G[q.g], q.real)); }
    return say(Object.assign(m, { kind: 'running', name: b.g, step: g[0], tone: 'run', word: L.word.run, pct, title, desc: S.join(desc.replace('{n}', g[3]), DARK.includes(b.g) && L.hold[out]), real: all, used: L.span(all), links: links(['log'], [out, 'win:' + out]),
      meta: b.g[0] === 'w' && !how.noHdr ? M.wait(round, s, g[3]) : b.g === 'again' || (b.g === 'link' && r.keys.some((q) => q[1] === 'wait')) ? M.round(round, s) : M.sec(s),
      black: (b.g === 'link' || b.g === 'again') && ((k > 0.3 && k < 0.46) || (k > 0.6 && k < 0.7)), note: L.win.note }));
  };
  // 结局。text：用哪一份字（试过的办法不会再让你做一遍）；act：等你动手时走到第几件事；hold：线刚拔下，要满 3 秒；step：停在哪一步；auto：会不会自动接着修
  S.finish = (name, { t0 = T0, end, text, act = 0, hold, ticks, step, auto = true, ...how } = {}) => {
    const r = R[name], L = S.L(); how = { low: !!r.low, ...how }; end = end || r.end; text = text || end;
    const e = END[text] || END[end], used = L.span(r.real), B = (b) => b && { label: L.btn[b[0]], do: b[1], plain: !!b[2] }, m = base(name), at = step ?? e[0], need = S.needText(text, auto), M = L.meta;
    past(r, r.len, t0, m, how); if (text === 'noLum') m.sums[4] = L.sum.noLum;
    // 三步清单已经写了怎么做，说明里就不再重复，只补一句再修会怎样
    const again = auto && !!L.need[text][3], list = end === 'replug'; if (list) { need[1] = S.join(need[1], again && L.actsMore); need[2] = null; }
    return say(Object.assign(m, { kind: end === 'done' ? 'done' : e[1] === 'fail' ? 'failed' : 'waiting', name: text, step: at, tone: e[1], word: L.word[{ cut: 'nodisplay', away: { away: 'nodisplay', dark: 'dark', gone: 'gone' }[text] || 'nopic', look: 'boot' }[end] || end], title: need[0], desc: need[1], next: need[2], act, ticks, real: r.real, used,
      links: ['cut', 'away', 'look', 'unread'].includes(end) ? links(['log']) : end === 'mode' ? links(['log']) : e[2] === set ? links(['log'], ['repairAgain', 'win:repair']) : links(['log'], ['settings']), primary: B(e[2]), second: B(e[3]), acts: list ? (again ? L.actsAuto : L.acts) : null,
      meta: end === 'failed' && name === 'failed' ? M.tried(used) : end === 'replug' ? (hold ? M.hold : M.acts[act]) : M[end === 'away' && text !== 'away' ? (M[text] ? text : 'half') : end] || '' }));
  };
})();
