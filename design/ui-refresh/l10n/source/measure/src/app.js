// 整个工具的状态机。界面上能点的每一处都是一个 do，S.step(状态, do) 得到下一个状态。
// 走查用的也是这一份：界面上看得见什么，它就试什么。
(() => {
  const S = window.SDM;
  S.windows = 'zh'; // 示意的 Windows 是简体中文，“跟随 Windows”就回到它
  S.app0 = { follow: true,
    app: 'on',        // on，off 已退出
    lang: 'zh',
    cable: 'in',      // in，half 线接着但没有画面，dark 接着但没亮，只亮着笔记本屏幕，out
    gone: false,      // 线拔下来已经满 3 秒，电脑认得出“断开过”
    fresh: false,     // 刚接上、刚开机、刚唤醒：可以自动修一次
    both: false,      // 笔记本屏幕也亮着
    pair: false,      // 线断开之前两块屏都亮着：插回来还是两块都亮，也就不会自动修
    only: '',         // 两块屏都亮时怎么办：'' 还没问过，one 接上后只亮这一台，both 两块都用
    pic: 'ok',        // ok，low 不到 5K60，soft 自己选的兼容画面，mode 自己或者游戏换的分辨率
    hdr: 'on',        // on，off 自己关的，lost Windows 认不出
    noHdr: false,     // HDR 是自己关的：修完也还它关着
    keys: 'on',       // on，off 自己关的，dead 服务停了
    lum: true,        // 显示器自己的亮度读得到（HDR 开着时用不到它）
    guard: true, auto: true, perm: true,
    blind: false,     // Windows 不回答，读不到现在的状态
    run: '', other: false, stuck: false, step: 1,
    was: 'lost',      // 这次修复开始时缺的是什么：lost 只缺 HDR，low 连 5K60 也没有。只影响小结的字
    ending: '',       // 正在停下：stop 结束这次修复，soft 换成兼容画面
    res: '',          // 还没解决的结果：replug reboot failed no5k broken lid multi cut，turnon HDR 认得却打不开，limit 自动修了太多次
    last: '',         // 上一次修复放的是哪一段；halt 是你自己结束的
    tried: [],        // 已经试过的办法：repair 再修一次，replug，reboot。不会让你做第二遍
    calm: false,      // 选了"先这样用"：不再催，也不再自己修
    busy: '',         // boot check keys hdr find lum only restart bye
    miss: '',         // 刚才没成的那一步：find found keys lum only uac hdr quick soft，nopic 修完外屏没有回来，boot 修到一半 Windows 重启了
    next: 'one',      // 只有原型用：下一次修复的结局
    leave: false,     // 修完再退出
    panel: false, row: '', ask: '', at: 'panel', why: false, menu: 0, win: false, uac: '', ext: '', note: '', start: false
  };

  /* ---------- 现在算哪种状态：从上往下，先中先算 ---------- */
  // 内屏亮着时，亮度键归 Windows，我们的服务停没停都一样能用；只亮着外屏，停了才是真的不起作用
  const numb = (a) => a.keys === 'dead' && !a.both && a.cable === 'in';
  const two2 = (a) => a.both && a.keys !== 'off' && (!a.only || (a.only === 'one' && (a.busy === 'only' || a.miss === 'only')));
  S.kind = (a) => a.app === 'off' ? 'quit' : ['boot', 'check', 'restart'].includes(a.busy) || (a.busy === 'only' && a.fresh) ? 'boot' : a.run ? 'run' : a.cable !== 'in' ? { half: 'nopic', dark: 'dark' }[a.cable] || 'nodisplay' : a.blind ? 'unread'
    : a.res && !a.calm ? a.res : ['low', 'soft'].includes(a.pic) && !a.calm ? 'low' : a.hdr === 'lost' && !a.calm ? 'plain' : numb(a) ? 'stopped' : two2(a) ? 'both' : a.pic !== 'ok' ? 'low' : a.hdr === 'lost' ? 'plain' : a.hdr === 'off' && !a.lum ? 'nolum' : 'ok';
  const ENDING = { stop: 'ending', soft: 'softing' };
  S.wordKey = (a, k = S.kind(a)) => (k === 'run' ? (a.ending ? ENDING[a.ending] : a.stuck ? 'stuck' : 'run') : k === 'plain' && !a.calm ? 'lost' : k === 'low' && a.pic !== 'low' ? a.pic : k === 'nopic' && a.miss === 'nopic' ? 'gone' : k);
  S.tone = (a, k = S.kind(a)) => ({ run: a.stuck ? 'act' : 'run', replug: 'act', reboot: 'act', lid: 'act', multi: 'act', turnon: 'act', low: a.calm || a.pic === 'mode' ? 'calm' : 'act', plain: a.calm ? 'calm' : 'act', failed: 'fail', no5k: 'fail', broken: 'fail', limit: 'fail', nodisplay: 'off', nopic: a.miss === 'nopic' ? 'fail' : 'off', dark: 'off', both: 'calm', stopped: 'calm', nolum: 'calm', boot: 'calm', unread: 'calm' }[k] || 'none');
  S.iconKey = (a, k = S.kind(a)) => ({ run: 'run', act: 'act', fail: 'fail', off: 'off', calm: 'calm' }[S.tone(a, k)] || 'ok');
  // 默认展开哪一行：要你看的事自己摊开，不用你去找。5K60 不在，结果就是画面那一行的事；在，就是 HDR 那一行的；HDR 又是你自己关的，剩下的只会是读不到亮度，就是亮度键那一行的
  const MINE = ['replug', 'reboot', 'failed', 'no5k', 'broken', 'lid', 'multi', 'turnon', 'limit'], spot = (a) => (a.pic !== 'ok' ? 'pic' : a.hdr === 'off' ? 'keys' : 'hdr');
  S.openRow = (a, k = S.kind(a)) => (k === 'nodisplay' || k === 'nopic' ? 'cable' : k === 'dark' ? 'pic' : k === 'stopped' || k === 'both' ? 'keys' : k === 'boot' || k === 'unread' ? 'pc' : MINE.includes(k) ? spot(a) : k === 'low' && a.pic !== 'low' ? 'pic' : a.calm ? '' : k === 'low' ? 'pic' : k === 'plain' ? 'hdr' : '');

  // 试过的办法不再让你做第二遍：先重插，不行再重启，因为重插只要几秒。自己没修成，先再修一次，还不成就换办法。都试过了就明说。USB 控制要重启才生效的那一种，重插也算数，所以也先叫你重插
  const LADDER = ['replug', 'reboot'], AGAIN = ['failed', 'broken', 'no5k', 'turnon'], add = (a, x) => (a.tried.includes(x) ? a.tried : [...a.tried, x].sort());
  S.verdict = (a, end) => { const did = (x) => a.tried.includes(x); return end !== 'reboot' && (LADDER.includes(end) ? !did(end) : !AGAIN.includes(end) || !did('repair')) ? end : LADDER.find((x) => !did(x)) || 'failed'; };
  S.needKey = (a, res = a.res) => { const t = (x) => a.tried.includes(x); return a.miss === 'quick' ? 'quick' : res === 'replug' ? (t('repair') ? 'replug3' : a.lum ? res : 'replugUsb') : res === 'reboot' ? (a.lum ? 'reboot2' : res) : res === 'failed' && t('replug') && t('reboot') ? (a.pic !== 'ok' ? 'failed3' : a.noHdr ? 'failedLum' : 'failed2') : res === 'cut' && !could(a) ? 'cut2' : res === 'broken' && a.miss === 'boot' ? 'brokenBoot' : res; };
  const endOf = (key, res) => S.ends[key] || S.ends[res], could = (a) => a.auto && a.perm && !a.both && !a.pair; // could：会不会自动接着修

  /* ---------- 面板里写什么 ---------- */
  // wait：正在做的那个按钮留在原处变淡，点了不再算。焦点也就不会跳到别处去
  const btn = (t, d, wait) => `<button class="btn" ${wait ? `data-was="${d}" aria-disabled="true"` : `data-do="${d}"`}>${t}</button>`, lnk = (t, d, c = '', wait) => `<button class="lnk ${c}" ${wait ? `data-was="${d}" aria-disabled="true"` : `data-do="${d}"`}>${t}</button>`;
  // 一段字：标题，现在怎样，下一步是谁的。第三段 go 是 [轮到你：, 做什么]，没有就不写
  S.saying = ([t, d, go]) => `<h3>${t}</h3>${d ? `<p>${d}</p>` : ''}${go ? `<p class="go"><b>${go[0]}</b>${go[1]}</p>` : ''}`;
  const acts = (...x) => `<div class="acts">${x.join('')}</div>`, p = (t) => `<p>${t}</p>`, two = S.saying;
  const sw = (t, d, on, wait) => `<div class="row"><span>${t}</span><button class="sw" role="switch" aria-label="${t}" aria-checked="${on}" ${wait ? `data-was="${d}" aria-disabled="true"` : `data-do="${d}"`}><i>${S.L().sw.on}</i><i>${S.L().sw.off}</i></button></div>`;
  // 要确认的事，面板和窗口共用
  const sound = (a) => a.cable === 'in' && a.pic === 'ok' && a.hdr !== 'lost' && !a.res && a.lum && !a.blind;
  S.askModel = (a) => {
    const A = S.L().ask, k = S.kind(a), W = {
      repair: a.miss === 'uac' ? [A.denied, 'repair:go'] : a.miss === 'gone' ? [A.missing, 'repair:go'] : sound(a) && numb(a) ? [A.only, 'keys:start'] : sound(a) ? [a.hdr === 'off' ? A.fineOff : A.fine, 'find'] : [a.both ? (a.only === 'one' ? A.repairOne : A.repairBoth) : A.repair, 'repair:go', A.uac], // 只有亮度键停了，才说画面不用修
      reboot: [A.reboot, 'reboot:go'], quit: k !== 'run' || a.other ? [A.quit, 'quit:go'] : a.stuck ? [A.quitStuck, 'quit:stop'] : [A.quitRun, 'quit:later'], stop: [A.stop, 'stop:go'], soft: [A.soft, 'soft:go'] }[a.ask];
    return W ? { title: W[0][0], text: S.join(W[0][1], W[2]), yes: { label: W[0][2], do: W[1] }, no: { label: W[0][3], do: 'ask:no' } } : null;
  };
  // 修复里的几句小结要看开始时的样子：只缺 HDR，就不说 5K60 也不对；自己关了亮度键或 HDR，就不说替你打开了
  S.how = (a) => ({ low: a.was === 'low', keysOff: a.keys === 'off', noHdr: a.noHdr, auto: could(a) });

  S.panelModel = (a, live) => S.speak(a.lang, () => {
    const L = S.L(), U = L.bright, B = L.btn, V = L.val, T = L.body, k = S.kind(a), N = (x) => S.needText(x, could(a)), rows = {}, away = k === 'nodisplay' || k === 'nopic', dark = k === 'dark', out = away || dark, low = ['low', 'soft'].includes(a.pic), boot = k === 'boot', deaf = k === 'unread', run = k === 'run', def = S.openRow(a, k), show = a.ask && a.at === 'panel' ? '' : a.row || def;
    const put = (id, v, st, body, cut) => { rows[id] = { id, label: L.row[id], v, st, cut, body: show === id ? body : '', can: id !== show || !!a.row }; };
    const fold = (id) => lnk(B.fold, 'row:' + id, 'end'), rest = (id) => (id !== def ? fold(id) : a.calm ? '' : lnk(B.accept, 'accept'));
    // 外屏是外屏，内屏是内屏：两个控件，两个名字，两个数。外屏名字下面写明现在调的是哪一种亮度
    // 两种亮度是两个数：HDR 开着是 SDR 内容亮度，关着是背光亮度。src 说明现在这个数是哪一个
    const hdrOn = a.hdr === 'on', lum = hdrOn || a.lum, bright = { on: !out && !boot && !deaf && !run && lum, name: U.ext, src: hdrOn ? 'sdr' : 'back', label: hdrOn ? U.sdr : U.back, say: hdrOn ? U.sdrSay : U.backSay, note: hdrOn ? U.sdrNote : lum ? U.backNote : a.res === 'reboot' ? U.lumBoot : a.res === 'replug' ? U.lumPlug : a.busy === 'lum' ? U.lumNow : a.miss === 'lum' ? (a.last === 'dim' ? U.lumFixed : U.lumAgain) : U.lumNote };
    if (!lum && !LADDER.includes(a.res)) bright.act = { label: B.tryAgain, do: 'lum:again', wait: a.busy === 'lum' };
    // 内屏：亮着才能调。没亮着只写它自己的数：程序这时改它，会被当成按了亮度键。它和外屏查没查完没有关系，只有正在修、程序刚打开的那一刻才写“—”。亮度键没在运行，就没有人替它守着原来的数，不能说“亮度不变”。lapBad 只在“全部状态”里用
    const known = !run && a.busy !== 'boot' && !a.lapBad, lit = a.both || out, inner = { name: U.lap, known, on: known && lit && a.busy !== 'only', label: U.none, note: a.lapBad ? U.lapUnread : !known ? '' : lit ? U.lapLit : a.keys === 'on' ? U.lapDark : U.lapOff };

    // 上一次修复的结果：该做什么，或者先放下。放下以后点开这一行，还是这些字和按钮，只是不催了
    const res = MINE.includes(a.res) ? a.res : '', at = res && spot(a), key = S.needKey(a), end = res && endOf(key, res);
    const tap = ([t, d, plain], i) => (plain || i ? lnk : btn)(B[t], { 'win:repair': 'ask:repair', 'win:reboot': 'ask:reboot' }[d] || d);
    // 展开原因时，标题还写着该做什么，下面只换成原因，面板不会更高
    const result = () => two(a.why ? [N(key)[0], T.why] : N(key)) + acts(...end.slice(2, 4).filter((x) => x[1] !== 'accept' || !a.calm).map(tap), a.calm || def !== at ? fold(at) : '') + acts(res === 'replug' ? lnk(a.why ? B.whyFold : B.why, 'why') : res === 'multi' ? lnk(B.settings, 'settings') : res === 'turnon' ? lnk(B.repairAgain, 'ask:repair') : '', lnk(B.steps, 'win:open'));

    const noPerm = a.auto && !a.perm;
    put('pc', noPerm ? V.perm : V.ready, 'ok', noPerm ? two(T.perm) + acts(btn(B.allow, 'auto:allow'), lnk(B.autoOff, 'auto'), fold('pc')) : p(S.join(T.auto, a.both && T.autoBoth)) + sw(L.sw.auto, 'auto', a.auto) + acts(fold('pc')));
    put('cable', a.busy === 'find' ? V.find : k === 'nopic' ? V.half : away ? V.out : V.in, away ? 'cut' : 'ok', away ? (a.busy === 'find' ? two(T.find) + acts(btn(B.find, 'find', true)) : a.miss === 'find' ? two(T.miss) + acts(btn(B.findAgain, 'find')) : a.miss === 'soft' ? two(N('softBad')) + acts(btn(B.find, 'find')) : a.miss === 'nopic' ? two(N('gone')) + acts(btn(B.find, 'find'), lnk(B.accept, 'accept')) : a.res === 'cut' ? two(N(key)) + acts(btn(B.find, 'find')) : two(k === 'nopic' ? T.half : a.res === 'replug' ? (a.gone ? T.outNow : T.outWait) : T.out) + acts(btn(B.find, 'find'))) : (a.busy === 'find' ? two(T.find) : p(a.miss === 'found' ? T.found : T.cable)) + acts(lnk(B.find, 'find', '', a.busy === 'find'), fold('cable')), a.miss === 'nopic' ? 'fail' : '');
    if (dark) put('pic', V.dark, 'cut', a.busy === 'only' ? two(T.darkNow) : two(a.miss === 'only' ? T.darkAgain : T.dark) + acts(btn(B.only, 'only:go'), lnk(B.both, 'only:both')));
    else if (at === 'pic') put('pic', V.low, 'cut', result(), a.calm ? '' : end[1]);
    else put('pic', a.pic === 'ok' ? V.pic : V.low, a.pic === 'ok' ? 'ok' : 'cut', a.pic === 'ok' ? p(S.join(T.pic, T.picMore)) + acts(lnk(B.settings, 'settings'), fold('pic')) : a.pic === 'mode' ? two(N('mode')) + acts(btn(B.settings, 'settings'), lnk(B.repair, 'ask:repair')) : two(N(a.pic === 'low' && a.noHdr ? 'lowOff' : a.pic)) + acts(btn(a.pic === 'soft' ? B.back5k : B.repair, 'ask:repair'), rest('pic')), a.calm || a.pic === 'mode' ? '' : 'act');
    const turn = a.busy === 'hdr';
    if (at === 'hdr') put('hdr', res === 'turnon' ? V.still : V.lost, 'cut', result(), a.calm ? '' : end[1]);
    else if (a.hdr === 'lost') put('hdr', V.lost, 'cut', low ? two(N('lostLow')) + acts(fold('hdr')) : two(N(a.calm ? 'lostCalm' : 'lost')) + acts(btn(a.last ? B.repairAgain : B.repair, 'ask:repair'), rest('hdr')), a.calm || low ? '' : 'act');
    else put('hdr', turn ? (hdrOn ? V.turningOff : V.turning) : V[a.hdr], 'ok', turn ? p(T.hdrWait) + sw(L.sw.hdr, 'hdr', !hdrOn, true) + acts(fold('hdr')) : (a.miss === 'hdr' ? two(T.hdrBad) : hdrOn ? two(T.hdrOn) : p(low ? T.hdrOffLow : T.hdrOff)) + (!low || hdrOn ? sw(L.sw.hdr, 'hdr', hdrOn) : '') + (hdrOn ? sw(L.sw.guard, 'guard', a.guard) : '') + acts(a.miss === 'hdr' ? lnk(B.settings, 'settings') : '', fold('hdr')));
    const slid = (t) => S.join(t, bright.on && T.slider), slide = ([t, d]) => [t, slid(d)]; // 滑块能用的时候才说它能用
    const dead = numb(a), wait = a.busy === 'keys', clash = k === 'both', move = a.busy === 'only', one = a.only === 'one';
    if (at === 'keys' && !a.calm) put('keys', a.keys === 'off' ? V.off : V.lost, 'cut', result(), end[1]); // 放下以后，这一行还给两个开关，要修点它下面的链接
    else put('keys', wait ? V.starting : move ? V.switching : a.keys === 'off' ? V.off : dead ? V.dead : a.both ? V.laptop : lum ? V.works : V.lost, dead || !lum || clash ? 'cut' : 'ok', dead ? (wait ? two(T.starting) + acts(btn(B.startKeys, 'keys:start', true)) : two(slide(a.miss === 'keys' ? T.deadAgain : T.dead)) + acts(btn(a.miss === 'keys' ? B.tryAgain : B.startKeys, 'keys:start'), a.miss === 'keys' ? lnk(B.log, 'log') : '') + acts(lnk(B.keysOff, 'keys:off')))
      : move ? two(one ? T.onlyNow : T.bothNow) + sw(L.sw.only, 'only', one)
      : clash ? two(a.miss === 'only' ? T.bothAgain : T.both) + acts(btn(a.miss === 'only' ? B.tryAgain : B.only, 'only:go'), lnk(B.both, 'only:both')) + sw(L.sw.keys, 'keys', true)
      : p(a.keys === 'off' ? slid(T.keysOff) : a.both ? slid(T.keysLap) : lum ? T.keysExt : T.keysLum) + sw(L.sw.keys, 'keys', a.keys !== 'off') + sw(L.sw.only, 'only', one) + acts(at === 'keys' ? lnk(B.repairAgain, 'ask:repair') + lnk(B.steps, 'win:open') : '', a.both && one ? lnk(B.onlyNow, 'only:go') : '', fold('keys')));

    const none = (...ids) => ids.forEach((id) => Object.assign(rows[id], { v: '', st: 'todo', cut: '', body: '', can: false }));
    if (boot) { none('cable', 'pic', 'hdr', 'keys'); Object.assign(rows.pc, { v: '', st: 'now', body: p(T.boot), can: false }); }
    if (deaf) { none('cable', 'pic', 'hdr', 'keys'); Object.assign(rows.pc, { v: V.unread, st: 'cut', body: show ? two(N('unread')) + acts(btn(B.tryAgain, 'look'), lnk(B.log, 'log')) : '', can: false }); }
    if (away) none('pic', 'hdr', 'keys'); if (dark) none('hdr', 'keys');
    const w = S.wordKey(a, k), m = { kind: k, lang: a.lang, word: L.word[w], tone: S.tone(a, k), pct: null, bright, inner };
    if (run) {
      const r = a.other ? { step: 1, meta: L.meta.other, title: N('other')[0], desc: N('other')[1], next: N('other')[2], pct: null } : live || S.at(a.run, 0, S.how(a)), on = [0, 2, 3, 4, 4][r.step] ?? 4;
      ['pc', 'cable', 'pic', 'hdr', 'keys'].forEach((id, i) => { const R = rows[id], v = r.past && r.past[id]; Object.assign(R, { can: false, cut: a.stuck && i === on ? 'act' : '', st: i < on ? (['low', 'lost', 'still'].includes(v) ? 'cut' : 'ok') : i > on ? 'todo' : a.stuck ? 'cut' : 'now', v: i < on ? { pc: V.ready, cable: V.in }[id] || V[v] : i === on ? (a.ending ? L.meta.ending : a.stuck ? L.meta.stuck : r.meta) : '', body: i !== on || (a.ask && a.at === 'panel') ? '' : a.ending ? two(N(ENDING[a.ending])) : a.stuck ? two(N('stuck')) + acts(btn(B.stop, 'ask:stop')) : two([r.title, r.desc, r.next]) }); });
      m.pct = a.ending || a.stuck ? null : r.pct; Object.assign(bright, { label: U.none, say: U.none, act: null, note: a.ending ? (a.leave ? U.endLeave : U.endNote) : a.leave ? U.leaveNote : U.runNote });
    }
    if (out || boot || deaf) Object.assign(bright, { label: U.none, say: U.none, act: null, note: k === 'nopic' ? U.halfNote : dark ? U.darkNote : out ? U.outNote : U.bootNote });
    m.rows = ['pc', 'cable', 'pic', 'hdr', 'keys'].map((id) => rows[id]);
    m.links = [run ? { label: B.steps, do: 'win:open' } : out || boot ? null : { label: B.repair, do: 'ask:repair' }, a.leave ? { label: B.stay, do: 'quit:undo' } : { label: B.settings, do: 'settings' }, { label: B.more, do: 'more' }].filter(Boolean);
    m.ask = a.at === 'panel' ? S.askModel(a) : null;
    // 图标的提示用 line；读屏的那一句照面板上摊开的写，两边不会各说各的
    m.line = L.line[k === 'ok' && a.hdr === 'off' ? 'okOff' : k === 'failed' && a.pic !== 'ok' ? 'no5k' : k === 'failed' && a.noHdr ? 'nolum' : w]; const seen = m.rows.find((r) => r.body), head = seen && seen.body.match(/<h3>(.*?)<\/h3>(?:<p>(.*?)<\/p>)?(?:<p class="go"><b>(.*?)<\/b>(.*?)<\/p>)?/);
    m.say = m.ask ? m.ask.title + S.gap(m.ask.title) + m.ask.text : m.word + S.gap(m.word) + (head ? S.tell(head[1], head[2], head[3] && [head[3], head[4]]) : m.line);
    return m;
  });

  S.menuModel = (a) => S.speak(a.lang, () => {
    const M = S.L().menu, k = S.kind(a), more = a.menu === 2, away = ['nodisplay', 'nopic', 'dark', 'boot'].includes(k);
    return [[
      { label: M.open, do: 'panel:open', first: true },
      k === 'run' || MINE.includes(k) ? { label: M.steps, do: 'win:open' } : { label: M.repair, do: 'ask:repair', off: away },
      '-', a.auto && !a.perm ? { label: M.autoPerm, do: 'auto:allow', on: false } : { label: M.auto, do: 'auto', on: a.auto }, { label: M.keys, do: 'keys', on: a.keys !== 'off' && !numb(a), off: k === 'run' || k === 'boot' || a.busy === 'keys' }, { label: M.guard, do: 'guard', on: a.guard }, '-',
      { label: M.settings, do: 'settings' }, { label: M.more, do: 'menu:more', sub: true, open: more }, '-', a.leave ? { label: M.stay, do: 'quit:undo' } : { label: M.quit, do: 'ask:quit' }
    ], more ? [{ label: M.log, do: 'log' }, { label: M.folder, do: 'folder' }, '-', { label: S.FOLLOW[a.lang], do: 'lang:auto', pick: !!a.follow }, ...S.menuOrder.map((l) => ({ label: S.T[l].name, do: 'lang:' + l, lang: S.T[l].tag, l, pick: !a.follow && l === a.lang })), '-', { label: M.back, do: 'menu:back' }] : null];
  });

  // 修复窗口：正在修、有结果、或者看上一次的结果。要确认的事写在当前这一步里，不另开窗口
  S.winModel = (a, live) => S.speak(a.lang, () => {
    const L = S.L(), B = L.btn, N = (x) => S.needText(x, could(a)), how = S.how(a), out = a.cable !== 'in', dark = a.cable === 'dark', low = ['low', 'soft'].includes(a.pic), bad = a.pic !== 'ok' || a.hdr === 'lost', usb = a.noHdr && a.pic === 'ok' && ['replug', 'reboot', 'failed'].includes(a.res), last = S.runs[a.last] ? a.last : 'one', ticks = [S.clock(S.T0 + 240), S.clock(S.T0 + 240)]; let m;
    if (a.run) m = { ...(live || S.at(a.run, 0, how)) };
    else if (S.kind(a) === 'boot' && (a.res !== 'replug' || a.busy === 'boot')) m = S.finish(last, { ...how, end: 'look', step: a.res === 'cut' ? a.step : 1 }); // 刚插回来，才接着写“开始复查”；刚开机的，先说正在检查
    else if (S.kind(a) === 'unread') m = S.finish(last, { ...how, end: 'unread' });
    else if (out && (dark || (a.res !== 'cut' && a.res !== 'replug'))) m = S.finish(last, { ...how, end: 'away', text: dark ? 'dark' : a.miss === 'soft' ? 'softBad' : a.miss === 'nopic' ? 'gone' : a.cable === 'half' ? 'half' : 'away', step: dark || a.miss === 'nopic' ? 1 : a.res ? S.ends[a.res][0] : a.miss === 'soft' ? a.step : 2 });
    // usb：HDR 是自己关的，差的只是读不到亮度，停在“恢复设置”那一步，不说是 HDR 的事
    else if (a.res) m = S.finish(last, { ...how, end: a.res, text: S.needKey(a), step: a.res === 'cut' ? a.step : usb ? 3 : undefined, act: out ? (a.gone ? 1 : 0) : S.kind(a) === 'boot' ? 2 : 0, hold: out && !a.gone, ticks });
    else if (bad) m = a.last === 'halt' ? S.finish('halt', { ...how, step: a.step }) : S.finish(last, { ...how, end: low ? a.pic : a.hdr === 'lost' ? 'lost' : 'mode', text: low ? (a.pic === 'low' && a.noHdr ? 'lowOff' : a.pic) : a.hdr === 'lost' ? (a.calm ? 'lostCalm' : 'lost') : 'mode' });
    else if (!a.lum && a.hdr !== 'on') m = S.finish(last, { ...how, end: 'noLumOff' }); // HDR 关着，亮度又读不到：滑块和亮度键都用不了，不能说修复完成
    else m = S.finish(last, { ...how, end: 'done', text: !a.lum ? 'noLum' : a.noHdr ? 'doneOff' : undefined });
    if (a.res === 'replug' && out && !dark && S.kind(a) !== 'boot') Object.assign(m, { primary: null, second: null, note: L.win.outNote }); // 外屏没亮着的时候线还接着，照旧给“只亮外屏”“两块都用”
    // 选了"先这样用"：字和按钮都还在，只是不催
    if (a.calm && !a.run && (bad || m.name === 'noLumOff') && !out) { const rest = [m.primary, m.second].filter((x) => x && x.do !== 'accept'); Object.assign(m, { tone: 'calm', word: L.word[S.wordKey(a)], primary: rest[0] || null, second: rest[1] || null }); }
    if (a.run && a.other) Object.assign(m, { name: 'other', step: 1, title: N('other')[0], desc: N('other')[1], next: N('other')[2], meta: L.meta.other, pct: null, black: false, times: [], sums: [], links: m.links.filter((x) => x.do === 'log') });
    else if (a.run && a.ending) { const [title, desc, next] = N(ENDING[a.ending]); Object.assign(m, { name: ENDING[a.ending], word: L.word[ENDING[a.ending]], title, desc, next, meta: L.meta.ending, pct: null, black: false, note: L.win.endNote, links: m.links.filter((x) => x.do === 'log') }); }
    else if (a.stuck) Object.assign(m, { name: 'stuck', kind: 'waiting', tone: 'act', word: L.word.stuck, title: N('stuck')[0], desc: N('stuck')[1], next: N('stuck')[2], meta: L.meta.stuck, pct: null, black: false, primary: { label: B.stop, do: 'win:stop' }, links: m.links.filter((x) => x.do !== 'win:stop') });
    const q = a.at === 'win' ? S.askModel(a) : null;
    if (q) Object.assign(m, { name: 'ask:' + a.ask + a.miss, asking: true, title: q.title, desc: q.text, next: null, acts: null, primary: q.yes, second: q.no });
    return S.say2(m);
  });

  /* ---------- 点了会怎样 ---------- */
  const shut = { panel: false, row: '', ask: '', at: 'panel', why: false, menu: 0, start: false };
  const cool = (a) => (['uac', 'gone'].includes(a.miss) ? '' : a.miss); // 收起提问，提问里的话也不留到下次。gone：修复程序不见了，按钮和没给许可时一样，只在“全部状态”里看得到
  // 自己关了 HDR，修复不等它，也就没有跟它有关的结局
  const start = (a, own) => ({ ...a, ...(own ? shut : { row: '', ask: '', at: 'panel', why: false }), uac: '', miss: '', busy: '', stuck: false, ending: '', fresh: false, blind: false, was: a.pic === 'ok' ? 'lost' : 'low', run: a.noHdr && ['two', 'replug', 'failed', 'lid', 'turnon'].includes(a.next) ? 'one' : a.next, next: 'one', res: '', calm: false, win: own || a.win, note: own || a.win || a.panel ? '' : 'auto' });
  const wake = (a) => (a.app === 'off' ? { ...a, ...shut, app: 'on', busy: 'boot', panel: true } : { ...a, ...shut, panel: true });
  const ask = (w) => (a) => ({ ...a, ...shut, panel: true, ask: w, miss: cool(a) });
  const inWin = (w) => (a) => ({ ...a, ...shut, win: true, ask: w, at: 'win', miss: cool(a) });
  // 5K60 没有回来时，"都试过了"的通知说的是 5K60；自己关了 HDR 的，说 HDR 还关着
  const told = (a, end, pic) => (end === 'failed' && pic !== 'ok' ? 'no5k' : end === 'failed' && a.noHdr ? 'noLumOff' : ['done', 'back'].includes(end) && a.noHdr ? end + 'Off' : end), lost = (a) => (a.noHdr ? 'off' : 'lost');
  const open = (a) => a.panel || a.win, good = (a) => S.runs[a.next].end === 'done';
  // 都好了。自己关掉的 HDR 还它关着；没说过只亮一台，就不动笔记本屏幕
  const fixed = (a) => ({ hdr: a.noHdr ? 'off' : 'on', pic: 'ok', both: a.both && a.only !== 'one', lum: true, res: '', tried: [], calm: false, miss: '' });
  const DO = {
    'icon': (a) => (a.panel ? { ...a, ...shut } : wake(a)), 'icon:menu': (a) => ({ ...a, ...shut, menu: a.menu ? 0 : 1 }),
    'start:menu': (a) => ({ ...a, ...shut, start: !a.start }), 'start': wake, 'panel:open': wake, 'more': (a) => ({ ...a, ...shut, menu: 1 }),
    'menu:more': (a) => ({ ...a, menu: a.menu === 2 ? 1 : 2 }), 'menu:back': (a) => ({ ...a, menu: 1 }),
    'why': (a) => ({ ...a, why: !a.why }), 'ask:no': (a) => ({ ...a, ask: '', at: 'panel', miss: cool(a) }),
    'ask:repair': ask('repair'), 'ask:reboot': ask('reboot'), 'ask:quit': ask('quit'), 'ask:stop': ask('stop'),
    'win:repair': inWin('repair'), 'win:reboot': inWin('reboot'), 'win:stop': inWin('stop'), 'win:soft': inWin('soft'),
    'repair:go': (a) => ({ ...a, uac: 'repair', ...(a.busy === 'bye' ? { busy: '', leave: false } : {}) }), 'auto:allow': (a) => ({ ...a, uac: 'auto' }),
    'uac:yes': (a) => (a.uac === 'auto' ? { ...a, uac: '', perm: true } : start(a, true)), 'uac:no': (a) => (a.uac === 'auto' ? { ...a, uac: '' } : { ...a, uac: '', miss: 'uac' }),
    'accept': (a) => ({ ...a, calm: true, win: false, row: '', why: false, ask: '', at: 'panel', note: '', miss: ['quick', 'nopic'].includes(a.miss) ? '' : a.miss }),
    'settings': (a) => ({ ...a, ...shut, ext: 'settings' }), 'log': (a) => ({ ...a, ...shut, ext: 'log' }), 'folder': (a) => ({ ...a, ...shut, ext: 'folder' }), 'ext:close': (a) => ({ ...a, ext: '' }),
    'win:open': (a) => ({ ...a, ...shut, win: true, note: '' }), 'win:close': (a) => ({ ...a, win: false, ...(a.at === 'win' ? { ask: '', at: 'panel', miss: cool(a) } : {}) }),
    // 开关：自己关掉的会被记住，程序不会过几秒又打开
    'keys': (a) => (numb(a) ? DO['keys:start'](a) : { ...a, keys: a.keys === 'off' ? 'on' : 'off', miss: '', row: a.panel ? 'keys' : '' }), 'keys:off': (a) => ({ ...a, keys: 'off', row: a.panel ? 'keys' : '', miss: '', busy: a.busy === 'keys' ? '' : a.busy }), 'guard': (a) => ({ ...a, guard: !a.guard }), 'auto': (a) => ({ ...a, auto: !a.auto }),
    'keys:start': (a) => ({ ...a, busy: 'keys', miss: '', ask: '', row: '' }), 'lum:again': (a) => ({ ...a, busy: 'lum', miss: '' }), 'hdr': (a) => ({ ...a, busy: 'hdr', miss: '' }), 'look': (a) => ({ ...a, busy: 'check', miss: '' }),
    'find': (a) => ({ ...a, busy: 'find', miss: '', row: a.cable !== 'in' ? '' : 'cable', ask: '' }),
    // 只亮这一台：在提问里选，或者以后在“亮度键”那一行改，都是同一个开关。关掉它，笔记本屏幕就亮回来
    'only:go': (a) => ({ ...a, only: 'one', busy: 'only', miss: '', fresh: false }), 'only:both': (a) => (a.cable === 'dark' ? { ...a, only: 'both', busy: 'only', miss: '', fresh: false } : { ...a, only: 'both', miss: '', busy: a.busy === 'only' ? '' : a.busy, row: a.panel ? 'keys' : '' }),
    'only': (a) => { const to = a.only === 'one' ? 'both' : 'one', turn = (to === 'both') !== a.both; return { ...a, only: to, miss: '', fresh: false, busy: a.run || (a.busy && a.busy !== 'only') ? a.busy : turn ? 'only' : '', row: a.panel ? 'keys' : '' }; },
    'reboot:go': (a) => ({ ...a, ...shut, win: false, note: '', ext: '', busy: 'restart' }),
    'quit:go': (a) => ({ ...a, ...shut, app: 'off', win: false, note: '', busy: '', miss: '', leave: false, run: '', other: false, stuck: false, ending: '', uac: '', fresh: false }), 'quit:later': (a) => ({ ...a, ...shut, leave: true }), 'quit:undo': (a) => ({ ...a, leave: false, busy: a.busy === 'bye' ? '' : a.busy }),
    // 停下不是一瞬间的事：先说"正在结束"，写回设置以后才算停好，最长约三分钟
    'stop:go': (a) => ({ ...a, ask: '', at: 'panel', miss: '', stuck: false, ending: 'stop', note: '' }), 'soft:go': (a) => ({ ...DO['stop:go'](a), ending: 'soft' }), 'quit:stop': (a) => ({ ...DO['stop:go'](a), leave: true }),
    'note:open': (a) => (['soft', 'back', 'backOff', 'first'].includes(a.note) ? { ...wake(a), note: '' } : { ...a, ...shut, win: true, note: '' }), 'note:close': (a) => ({ ...a, note: '' }),
    'away': (a) => ({ ...a, ...shut, ...(a.at === 'win' ? { ask: a.ask, at: 'win' } : { miss: cool(a) }) }),
    // Esc 永远只退一步
    'esc': (a) => (a.uac ? DO['uac:no'](a) : a.start ? { ...a, start: false } : a.menu ? { ...a, menu: a.menu - 1 } : a.panel ? (a.ask ? DO['ask:no'](a) : a.row ? { ...a, row: '', why: false } : a.why ? { ...a, why: false } : { ...a, ...shut }) : a.ext ? { ...a, ext: '' } : a.win ? (a.ask ? DO['ask:no'](a) : { ...a, win: false }) : a),

    /* 自己会来的，都有时间上限 */
    // 换了一次 Windows：没做完的修复算中途停了，重启这一招算试过了。兼容画面到这时为止
    'on:restart': (a) => ({ ...S.app0, lang: a.lang, follow: a.follow, next: a.next, cable: a.cable, both: a.both && a.only !== 'one', pair: a.pair, only: a.only, pic: a.pic === 'soft' ? 'low' : a.pic, hdr: a.hdr, noHdr: a.noHdr, keys: a.keys === 'dead' ? 'on' : a.keys, lum: a.lum, guard: a.guard, auto: a.auto, perm: a.perm, res: a.run && !a.other ? 'broken' : a.res, last: a.run || a.last, was: a.was, step: a.step, calm: a.calm && a.pic !== 'soft', tried: a.res === 'reboot' ? add(a, 'reboot') : a.tried, miss: a.run && !a.other ? 'boot' : '', fresh: true, busy: 'boot' }),
    'on:restartbad': (a) => ({ ...a, busy: '' }),
    'on:boot': (a) => (a.cable !== 'in' ? { ...a, busy: '' } : DO['on:check'](a)), 'on:bootbad': (a) => ({ ...a, busy: '', blind: a.cable === 'in' }),
    // 读一遍：好了就清掉；没好，刚接上、刚开机、刚唤醒的那一次可以自动修；不能自动修，就照读到的写，不编造没发生过的修复
    'on:check': (a) => {
      const b = { ...a, busy: '', miss: (a.both && a.miss === 'only') || a.miss === 'boot' ? a.miss : '', lum: a.lum || (a.fresh && good(a)), fresh: false, blind: false }, bad = a.res || a.hdr === 'lost' || ['low', 'soft'].includes(a.pic), quiet = a.calm || ['soft', 'mode'].includes(a.pic);
      if (a.both && a.only === 'one' && a.miss !== 'only') return { ...b, fresh: a.fresh, busy: 'only' }; // 说过只亮这一台：先关掉笔记本屏幕，再接着看。关不掉也接着看
      if (!bad) return b;
      const did = LADDER.includes(a.res) && a.tried.includes(a.res), own = a.fresh && a.auto && a.perm && !quiet && !a.both; // did：叫你做的事真的做过了；own：可以自动修
      if (good(a) && (did || (a.fresh && !quiet && !own))) return { ...b, ...fixed(a), next: 'one', note: open(a) ? '' : told(a, 'back') };
      const res = did ? S.verdict(a, a.res) : a.res === 'cut' ? '' : a.res;
      if (quiet) return { ...b, res };
      if (own) return start(b, false);
      return { ...b, next: 'one', hdr: lost(a), res, note: open(a) || !res || res === a.res ? '' : told(a, res, a.pic) };
    },
    'on:checkbad': (a) => ({ ...a, busy: '', blind: true }),
    'on:gone': (a) => ({ ...a, gone: true }),
    'on:note': (a) => ({ ...a, note: '' }), 'on:keys': (a) => ({ ...a, busy: '', keys: 'on' }), 'on:keysbad': (a) => ({ ...a, busy: '', miss: 'keys' }), 'on:lum': (a) => ({ ...a, busy: '', lum: true }), 'on:lumbad': (a) => ({ ...a, busy: '', miss: 'lum' }),
    // HDR 开了，5K60 也在，上一次修复的结果就作废：剩下的只会是读不到背光，HDR 开着用不到它
    'on:hdr': (a) => ({ ...a, busy: '', hdr: a.hdr === 'on' ? 'off' : 'on', noHdr: a.hdr === 'on', ...(a.hdr === 'off' && a.pic === 'ok' ? { res: '', tried: [] } : {}) }), 'on:hdrbad': (a) => ({ ...a, busy: '', miss: 'hdr' }),
    // 想打开的时候，Windows 已经不给 HDR 了：那就不是你关着，是没有了，要修
    'on:hdrgone': (a) => ({ ...a, busy: '', miss: '', hdr: 'lost', noHdr: false, calm: false, last: '' }),
    'on:find': (a) => (a.cable === 'half' ? DO['world:in']({ ...a, busy: '' }) : { ...a, busy: '', miss: a.cable === 'out' ? 'find' : 'found' }),
    'on:only': (a) => (a.cable === 'dark' ? { ...a, cable: 'in', both: a.only === 'both', busy: 'check', fresh: true } : { ...a, both: a.only === 'both', busy: a.fresh ? 'check' : '' }), 'on:onlybad': (a) => (a.cable === 'dark' ? { ...a, busy: '', miss: 'only' } : { ...a, busy: a.fresh ? 'check' : '', miss: a.only === 'one' ? 'only' : '' }),
    'on:run': (a) => {
      if (a.other) return { ...a, run: '', other: false, busy: 'check', fresh: false };
      const r = S.runs[a.run], raw = a.noHdr && ['replug', 'failed', 'lid', 'turnon'].includes(r.end) ? 'done' : r.end; // 自己关了 HDR，就不为它催你
      if (raw === 'gone') return { ...a, run: '', stuck: false, res: '', cable: 'half', both: false, pair: a.both && a.only !== 'one', hdr: lost(a), miss: 'nopic', tried: add(a, 'repair'), calm: false, leave: false, last: a.run, ask: '', at: 'panel', note: open(a) ? '' : 'gone' };
      const ok = raw === 'done', end = S.verdict(a, raw), pic = ok ? 'ok' : raw === 'no5k' ? 'low' : ['multi', 'broken'].includes(raw) ? a.pic : 'ok';
      return { ...a, ...(ok ? { ...fixed(a), lum: a.run !== 'dim' } : { res: end, hdr: lost(a), pic, both: a.both && a.only !== 'one', lum: raw === 'reboot' ? false : a.lum, tried: AGAIN.includes(raw) ? add(a, 'repair') : a.tried, calm: false, leave: false }),
        next: raw === 'reboot' && end === 'replug' ? 'reboot' : a.next, // 只有原型用：重插以后还是要重启，好让人看到下一步
        run: '', stuck: false, last: a.run, ask: '', at: 'panel', keys: a.keys === 'dead' ? 'on' : a.keys, note: open(a) ? '' : ok && a.run === 'dim' ? (a.noHdr ? 'noLumOff' : 'noLum') : told(a, end, pic), busy: ok && a.leave ? 'bye' : a.busy };
    },
    'on:hang': (a) => DO['on:run']({ ...a, run: 'broken' }), // 停住十分钟还不动，自己停下
    'on:end': (a) => { const b = { ...a, run: '', ending: '', res: '', busy: a.leave ? 'bye' : a.busy }, n = (x) => (a.leave || a.panel || a.win ? '' : x); return a.ending === 'soft' ? { ...b, pic: 'soft', hdr: lost(a), calm: true, win: false, note: a.panel || a.leave ? '' : 'soft' } : { ...b, last: 'halt', hdr: lost(a), calm: false, note: n('halt') }; },
    // 换兼容画面时等了一分钟，外屏还没有回来：不退出，告诉你怎么办。画面后来自己来了，还是换成兼容画面
    'on:endbad': (a) => ({ ...a, run: '', ending: '', res: '', cable: 'half', both: false, pic: 'soft', hdr: lost(a), calm: true, leave: false, miss: 'soft', note: open(a) ? '' : 'softBad' }),
    'on:bye': (a) => DO['quit:go'](a),

    /* 外面发生的 */
    'world:out': (a) => ({ ...a, cable: 'out', gone: false, fresh: false, blind: false, both: false, pair: a.cable === 'in' ? a.both && a.only !== 'one' : a.pair, busy: ['boot', 'restart'].includes(a.busy) ? a.busy : '', run: '', other: false, stuck: false, ending: '', last: a.other ? a.last : a.run || a.last, res: a.run && !a.other ? 'cut' : a.res, calm: a.run && !a.other ? false : a.calm, leave: false, row: '', why: false, miss: '', note: '', uac: '', ask: a.ask === 'quit' ? 'quit' : '', at: 'panel' }),
    // 退出以后接上线，什么都不做，等下次打开再看。拔下不到 3 秒就插回来，电脑没当它断开过，不算试过。兼容画面到重新接线为止
    'world:in': (a) => { const asked = a.res === 'replug' && a.cable === 'out', quick = asked && !a.gone && a.app === 'on' && !a.tried.includes('replug'), b = { ...a, ...(a.pic === 'soft' && a.cable === 'out' ? { pic: 'low', calm: false } : {}), cable: 'in', both: a.pair, pair: false, gone: false, fresh: true, miss: '', tried: asked && !quick ? add(a, 'replug') : a.tried }; return a.app === 'off' || ['boot', 'restart'].includes(a.busy) ? b : quick ? { ...b, busy: '', fresh: false, miss: a.calm ? '' : 'quick' } : { ...b, busy: 'check' }; },
    // 按了 Win + P 选“仅电脑屏幕”：线接着，外屏没亮。这是你自己选的，不替你改回来
    'world:dark': (a) => ({ ...a, cable: 'dark', both: false, pair: false, miss: '', row: '', why: false, note: '', ask: a.ask === 'quit' ? 'quit' : '', at: 'panel' }),
    'world:half': (a) => ({ ...DO['world:out'](a), cable: 'half' }), 'world:both': (a) => ({ ...a, both: true, miss: '' }), 'world:wake': (a) => ({ ...a, busy: 'check', fresh: true, miss: '' }), 'world:reboot': (a) => DO['on:restart'](a),
    'world:lost': (a) => ({ ...a, hdr: 'lost', calm: false, last: '', row: '', miss: '' }), 'world:low': (a) => ({ ...a, pic: 'low', hdr: lost(a), calm: false, last: '', row: '', miss: '' }), 'world:mode': (a) => ({ ...a, pic: 'mode', last: '', row: '', miss: '' }), 'world:hdron': (a) => ({ ...a, hdr: 'on', noHdr: false, res: '', tried: [], calm: false, last: '', miss: '' }), 'world:dead': (a) => ({ ...a, keys: 'dead', miss: '' }), 'world:hdroff': (a) => ({ ...a, hdr: 'off', noHdr: true, miss: '' }), 'world:nolum': (a) => ({ ...a, lum: false, miss: '' }),
    'world:stuck': (a) => ({ ...a, stuck: true, note: open(a) ? '' : 'stuck' }), 'world:move': (a) => ({ ...a, stuck: false, ask: a.ask === 'stop' ? '' : a.ask, at: a.ask === 'stop' ? 'panel' : a.at }), 'world:perm': (a) => ({ ...a, perm: false }), 'world:other': (a) => ({ ...a, run: 'one', other: true, ask: '', at: 'panel', miss: '', note: '', row: '' })
  };
  S.DO = DO;
  // "刚接上"只在接下来那一次检查里有用；"拔够 3 秒"只在等你重插的时候有用
  const tidy = (a) => { const f = a.fresh && (a.app === 'off' || a.blind || ['boot', 'check', 'only', 'restart'].includes(a.busy)), g = a.gone && a.cable === 'out' && a.res === 'replug'; return f === a.fresh && g === a.gone ? a : { ...a, fresh: f, gone: g }; };
  S.step = (a, d) => {
    if (d.startsWith('row:')) { const id = d.slice(4); return { ...a, row: a.row === id || S.openRow(a) === id ? '' : id, ask: '', why: false }; }
    if (d === 'lang:auto') return { ...a, lang: S.windows, follow: true }; if (d.startsWith('lang:')) return { ...a, lang: d.slice(5), follow: false };
    const f = DO[d]; if (!f) throw new Error('没有定义：' + d); return tidy(f(a));
  };

  /* ---------- 外面什么时候会发生什么 ---------- */
  const rest = (a) => a.app === 'on' && !a.run && !a.busy && !a.uac && a.cable === 'in' && !a.blind;
  S.world = {
    'world:out': (a) => a.cable !== 'out' && a.busy !== 'restart', 'world:in': (a) => ['out', 'half'].includes(a.cable) && a.busy !== 'restart', 'world:half': (a) => rest(a), 'world:both': (a) => rest(a) && !a.both, 'world:dark': (a) => rest(a), 'world:lost': (a) => rest(a) && a.hdr === 'on', 'world:low': (a) => rest(a) && ['ok', 'mode'].includes(a.pic) && !a.res, 'world:mode': (a) => rest(a) && a.pic === 'ok' && !a.res,
    'world:dead': (a) => a.app === 'on' && !a.run && !a.busy && a.keys === 'on', 'world:hdroff': (a) => rest(a) && a.hdr === 'on', 'world:hdron': (a) => rest(a) && a.pic === 'ok' && (a.hdr === 'off' || a.res === 'turnon'), 'world:nolum': (a) => rest(a) && a.hdr !== 'on' && a.lum, 'world:stuck': (a) => !!a.run && !a.other && !a.stuck && !a.ending, 'world:perm': (a) => a.app === 'on' && a.auto && a.perm && !a.busy && !a.uac, 'world:wake': (a) => rest({ ...a, blind: false }),
    // 下面几件只在走查里发生，桌面上不放按钮
    'world:move': (a) => !!a.run && a.stuck, 'world:other': (a) => rest(a), 'world:reboot': (a) => a.busy !== 'restart' && !a.uac
  };
  S.knobs = Object.keys(S.world).slice(0, 15);
  S.soon = (a) => [a.busy && 'on:' + a.busy, ['keys', 'lum', 'only', 'hdr', 'boot', 'check', 'restart'].includes(a.busy) && `on:${a.busy}bad`, a.busy === 'hdr' && a.hdr === 'off' && 'on:hdrgone', a.run && a.ending && 'on:end', a.run && a.ending === 'soft' && 'on:endbad', a.run && a.stuck && 'on:hang', a.run && !a.stuck && !a.ending && 'on:run', a.cable === 'out' && a.res === 'replug' && !a.gone && a.app === 'on' && a.busy !== 'restart' && 'on:gone', a.note && 'on:note'].filter(Boolean);

  /* ---------- 这一刻看得见、点得动的全部东西 ---------- */
  const dos = (h) => [...h.matchAll(/data-do="([^"]+)"/g)].map((x) => x[1]);
  S.visible = (a) => {
    const z = { sys: [], bar: ['start:menu'], start: [], menu: [], panel: [], win: [], ext: [], note: [] };
    if (a.busy === 'restart') return { sys: [] };
    if (a.uac) return { sys: ['uac:yes', 'uac:no'] };
    if (a.app === 'on') z.bar.push('icon', 'icon:menu');
    if (a.start) z.start.push('start');
    if (a.menu) S.menuModel(a).forEach((l) => l && l.forEach((x) => x !== '-' && !x.off && z.menu.push(x.do)));
    if (a.panel) { const m = S.panelModel(a); m.rows.forEach((r) => { if (r.can) z.panel.push('row:' + r.id); z.panel.push(...dos(r.body)); }); if (m.bright.act && !m.bright.act.wait) z.panel.push(m.bright.act.do); z.panel.push(...(m.ask ? [m.ask.yes.do, m.ask.no.do] : m.links.map((x) => x.do))); }
    if (a.win) { const m = S.winModel(a); z.win.push('win:close', ...m.links.map((x) => x.do), ...[m.second, m.primary].filter(Boolean).map((x) => x.do)); }
    if (a.ext) z.ext.push('ext:close');
    if (a.note) z.note.push('note:open', 'note:close');
    return z;
  };
  S.moves = (a) => { const v = Object.values(S.visible(a)).flat(); if (a.uac || a.start || a.menu || a.panel || a.ext || a.win) v.push('esc'); if (!a.uac && (a.start || a.menu || a.panel)) v.push('away'); return [...new Set(v)]; };
})();
