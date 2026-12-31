// The walk folds results that have the same buttons into one (no5k, limit, broken → failed, lid → multi). Their texts differ,
// so every result is put in here with everything that changes the height of a panel next to it.
(() => {
  const P = STATES.panels, W = STATES.windows, TRIED = [[], ['repair'], ['replug'], ['repair', 'replug'], ['reboot', 'replug']];
  for (const res of ['no5k', 'limit', 'lid', 'broken', 'multi', 'failed', 'replug', 'reboot', 'turnon'])
    for (const pic of res === 'no5k' ? ['low'] : ['ok', 'low'])
      for (const tried of TRIED) {
        if (tried.includes(res)) continue;
        for (const keys of ['on', 'dead', 'off']) for (const [lum, miss] of [[true, ''], [false, ''], [false, 'lum']]) for (const both of [false, true]) for (const auto of [true, false]) P.push([{ panel: true, hdr: 'lost', last: 'one', res, pic, tried, keys, lum, miss, both, only: both ? 'both' : '', auto }, null]);
        for (const miss of ['', 'uac', 'gone']) for (const both of [false, true]) { const a = { hdr: 'lost', last: 'one', res, pic, tried, miss, both, only: both ? 'both' : '', ask: 'repair' }; P.push([{ ...a, panel: true }, null]); W.push([{ ...a, win: true, at: 'win' }, null]); }
        for (const lum of [true, false]) for (const auto of [true, false]) W.push([{ win: true, hdr: 'lost', last: 'one', res, pic, tried, lum, auto }, null]);
      }
  for (const o of [{ res: 'broken', miss: 'boot' }, { res: 'replug', miss: 'quick' }, { res: 'cut', cable: 'out' }, { cable: 'half', miss: 'soft', pic: 'soft' }, { cable: 'half', miss: 'nopic' }, { hdr: 'off', noHdr: true, lum: false, res: 'failed', tried: ['reboot', 'replug'] }])
    for (const auto of [true, false]) { P.push([{ panel: true, hdr: 'lost', last: 'one', auto, ...o }, null]); W.push([{ win: true, hdr: 'lost', last: 'one', auto, ...o }, null]); }
})();
