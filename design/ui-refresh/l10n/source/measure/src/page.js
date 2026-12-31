// 原型页自己的字：说明、示意的 Windows 部分、每一处怎么退回去。产品的字在 lang.js，两边不混。
(() => {
  const S = window.SDM;
  S.P = {
    zh: {
      title: '悬线：Studio Display XDR 托盘工具原型', name: '悬线', nav: '页内目录', light: '浅色', dark: '深色', theme: '主题', langs: '语言',
      desk: ['试一试', '左键点右下角的图标打开面板，右键打开菜单。面板里带下划线的都能点。桌面上面这排按钮模拟外面发生的事，最后两个是键盘上的亮度键。下面那行字随时告诉你在哪、怎么回去。'],
      film: ['修复过程', '各种结局连着自动播放。先后和秒数取自这台电脑的真实修复记录，只是放快了。标着“估计”的几种没有这样的记录，时间是借用或估计的。想看哪种就点哪种，也可以拖下面的进度。'],
      pair: ['两种语言', '同一个时刻，左边中文，右边英文。中文的四个字往下挂；英文没有竖排的字，整个词转过来挂着，像书脊。点页面上的“简体中文”或“English”，整页一起换。'],
      ways: ['怎么回去', '每个地方怎么退出来，都在这里。点一行，上面的桌面就跳到那里，你可以自己试。'],
      stuck: ['旧界面会卡住的地方', '读了 2026 年 12 月以前的旧程序和它的日志，找到这些走不下去的地方。', ['以前', '会怎样', '悬线里怎么走'], ['', '新代码修好了一半', '新代码已修好'], (a, b, c) => `一共 ${a} 处。新代码已修好 ${c} 处，修好一半 ${b} 处，要等装上新版才有。`],
      all: ['全部状态', '面板、修复窗口、菜单、图标和通知。换语言、换深浅色，这里跟着换。'],
      groups: ['面板', '修复窗口', '右键菜单', '托盘图标', '通知', '外屏的亮度提示'],
      world: { cap: '外面发生的事', next: '下一次修复', 'world:out': '拔掉雷雳线', 'world:in': '插回雷雳线', 'world:lost': 'HDR 突然没了', 'world:low': '掉到 2560 × 1440', 'world:dead': '亮度服务自己停了', 'world:hdroff': '在 Windows 里关掉 HDR', 'world:hdron': '在 Windows 里打开 HDR', 'world:nolum': '读不到外屏的亮度', 'world:half': '线接着但没有画面', 'world:both': '内屏也亮了', 'world:dark': '按 Win + P 只留内屏', 'world:mode': '自己或游戏改了分辨率', 'world:stuck': '修复卡住不动', 'world:perm': '自动修复的许可没了', 'world:wake': '从睡眠中醒来', 'key-1': '按亮度键 −', key1: '按亮度键 ＋' },
      films: { one: '一轮修好', two: '两轮修好', replug: '要重新插拔', reboot: '要重启', lid: '要打开盖子', multi: '还有别的显示器', failed: '没有修好', no5k: '5K60 没回来', broken: '中途停了', turnon: 'HDR 打不开', gone: '外屏没回来' },
      pl: { group: '结局', play: '播放', pause: '暂停', track: '回放进度', run: (t, k, g) => `${g ? '估计' : '真实'} ${t} · 快放 ${k} 倍`, used: (t, g) => `${g ? '估计' : '真实'}用时 ${t}`, wait: '停在这里，等你动手' },
      sys: { hint: '（示意）', start: '开始', startMenu: '开始菜单', reset: '重新来过', yes: '是', no: '否', close: '关闭', noteClose: '关掉通知',
        uac: { repair: ['用户账户控制', '你要允许此应用对你的设备进行更改吗？', 'Windows PowerShell<br>已验证的发布者：Microsoft Windows'], auto: ['用户账户控制', '你要允许此应用对你的设备进行更改吗？', 'Windows PowerShell<br>已验证的发布者：Microsoft Windows'] },
        black: '屏幕黑着。真实修复里，这一步大约 50 秒，会黑几次。', restart: 'Windows 正在重启。真实情况下要几分钟。',
        settings: ['Windows 设置', '显示', '这里是 Windows 自己的显示设置，可以开关 HDR、改分辨率、选用哪几台显示器。关掉它，图标还在任务栏右边。'], log: ['记事本', '修复日志', '这里会打开修复日志的文本文件。关掉它，图标还在任务栏右边。'], folder: ['文件资源管理器', '安装目录', '这里会打开安装目录。关掉它，图标还在任务栏右边。'] },
      foot: '时间来自真实记录，标着“估计”的除外；百分比按步骤算，钟点是示例。西文显示的是电脑上已装的 Garamond，正式版随程序带 EB Garamond。',
      state: { ok: '一切正常', run: '正在修复', replug: '要重新插拔', reboot: '要重启', reboot2: '重插没用，换成重启', lid: '要打开盖子', multi: '还有别的显示器', failed: '没有修好', failed2: '两种办法都试过', no5k: '5K60 没有恢复', noLum: '修好了，只差读亮度', noLumOff: '修完还是读不到亮度', back: '重启之后好了', doneOff: '修好了，HDR 还关着', backOff: '好了，HDR 还关着', replugUsb: '要重新插拔，差 USB 控制', failedLum: '两种办法都试过，读不到亮度', calmLum: '读不到亮度，选了“先这样用”', dark: '外屏没有亮着', darkNow: '正在点亮外屏', darkBad: '没能点亮外屏', mode: '自己改了分辨率', turnon: 'HDR 没有打开', limit: '自动修复停下了', gone: '修完外屏没回来', brokenBoot: '修到一半 Windows 重启了', keysOff: '自己关了亮度键', undo: '修到最后几步', replug3: '修了两次没成，换成重插', failed3: '两种办法都试过，不到 5K60', wait3: '刚拔下，先等 3 秒', back3: '可以插回去了', quick: '拔得太快', cut2: '修到一半拔了线，要自己修', away: '窗口开着，线拔了', lost2: '修好后 HDR 又没了', unread: '读不到显示器的状态', other: '别处正在修复', hdrbad: '没能打开 HDR', stuckQuit: '修复停住时退出', broken: '中途停了', half: '线接着，没有画面', both: '内屏也亮着', use2: '选了“两块都用”', lapBad: '读不到内屏的亮度', softBad: '没能换成兼容画面', hudSdr: 'HDR 开着', hudBack: 'HDR 关着', hudMax: '已经到头', hudBad: '没有调成', bothBad: '没能关掉内屏', low: '不到 5K60', soft: '兼容画面', lost: 'HDR 没了', calm: '选了“先这样用”', calmLow: '不到 5K60，选了“先这样用”', stopped: '亮度服务已停', out: '显示器未连接', cut: '修到一半拔了线', boot: '刚启动', ask: '开始修复前', denied: '没有给许可', missing: '修复程序不见了', softing: '正在换成兼容画面', recheck: '插回来，正在复查', look: '刚唤醒，正在检查', first: '第一次安装以后', finding: '正在重新找显示器', nofind: '重新找过，还是没有', keying: '正在恢复亮度键', keysBad: '亮度键没能恢复', moving: '正在关掉内屏', quit: '退出前', done: '修复完成', stuck: '修复停住了', ending: '正在结束', halt: '自己结束了修复', hdroff: '自己关了 HDR', nolum: '读不到亮度', row: '展开一行', perm: '缺少许可', act: '要你动手', off: '没接显示器', calmI: '可用，但有一项停着', fail: '没有修好' },
      where: {
        uac: ['Windows 在问许可', '点“否”或按 Esc，退回刚才那一步，什么都不会改。'], off: ['已经退出', '点左下角的“开始”，打开“Studio Display”，图标和面板就回来了。'], restart: ['Windows 正在重启', '开机后图标自己回来，结果会用通知告诉你。'],
        start: ['开始菜单', '点“Studio Display”会直接打开面板。按 Esc 或点别处关掉。'], menu2: ['菜单的第二层', '点“返回”或按 Esc 回上一层，点别处全部关掉。'], menu: ['右键菜单', '开关点一下就变，再点一下变回来。按 Esc 或点别处关掉。'],
        ask: (no) => ['等你确认', `点“${no}”或按 Esc，回到面板。`], askWin: (no) => ['等你确认', `点“${no}”或按 Esc，回到刚才的画面。`], row: ['展开了一行', '再点一次这一行、点“收起”，或按 Esc。'],
        act: (t) => ['等你处理', `不想现在处理，就点“${t}”，颜色会退掉，以后随时能再修。`], out: ['线拔着', '插回去就接着检查。面板可以关，图标会一直说明现在的情况。'], half: ['线接着，没有画面', '画面来了会自动接着检查，也可以“重新找一次”。面板可以关，图标会一直说明现在的情况。'], stuck: (t) => ['修复停住了', `点“${t}”就能停下。不管它也行，再过十分钟（这里是 30 秒）它自己停。`], run: ['正在后台修复', '面板可以关，修复不会停。点图标随时回来看。'], panel: ['面板开着', '按 Esc、点别处，或再点一次图标，都会关上。'],
        ext: ['在 Windows 自己的窗口里', '关掉它就回到桌面。图标一直在任务栏右边。'], winRun: (t) => ['修复窗口开着', `可以随时关掉，修复不会停。点图标，再点“${t}”就能重新打开。`], winAct: (t) => ['修复窗口等你处理', `关掉也没关系，点图标还能看到。不想处理就点“${t}”。`], win: ['修复窗口开着', '点“关闭”、右上角的叉，或按 Esc。'],
        dark: ['外屏没有亮着', '选一种用法，外屏就会亮。面板可以关，图标会一直说明现在的情况。'], note: ['桌面', '点通知看结果。错过了也没关系，点图标一样能看到。'], ending: ['正在停下', '面板和窗口都可以关。停好以后，图标和通知会告诉你。'], bye: ['修好了，马上退出', '不想退出，点图标，再点“不退出了”。'], boot: ['正在检查', '几秒钟就好，不用等在这里。'], desk: ['桌面', '左键点图标打开面板，右键打开菜单。'],
        keyLap: ['亮度键调了内屏', '内屏亮着，或者没接外屏，亮度键就只归内屏。外屏的数没有动。'], keyExt: ['亮度键调了外屏', '写着“外屏”的提示是这个工具的，数是外屏真实的。下面那条是 Windows 自己的，写的是内屏，内屏随后放回原来的数。'], keyBad: ['外屏没有调成', '提示里会直接说。Windows 自己的那条写的是内屏。'], keyNone: ['外屏没有变', '亮度键这时不归这个工具管：你关掉了它，或者正在修复、正在检查。Windows 自己的提示写的是内屏。']
      },
      tree: [
        [0, '桌面', '左键点图标开面板，右键开菜单', []],
        [1, '面板', 'Esc、点别处，或再点一次图标', ['icon']],
        [2, '展开一行', '收起、再点这一行，或 Esc', ['icon', 'row:cable']],
        [2, '问你要不要修复', '先不修，或 Esc', ['world:lost', 'icon', 'ask:repair']],
        [3, 'Windows 问许可', '点“否”：什么都没改，还停在刚才那一步。托盘已经有管理员权限时，Windows 不会问', ['world:lost', 'icon', 'ask:repair', 'repair:go']],
        [4, '修复窗口', '随时能关，修复不停；点“结束这次修复”或按住空格 2 秒，它就停下', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes']],
        [5, '修好了', '关闭', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'on:run']],
        [5, '要重新插拔', '插回去自动再查，没用就换成重启；也可以“先这样用”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'on:run'], 'replug'],
        [5, '要重启', '重启后自动再查，没用就明说；也可以“先这样用”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', { tried: ['replug'] }, 'on:run'], 'reboot'],
        [5, '要打开盖子', '打开后再修一次；也可以“先这样用”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'on:run'], 'lid'],
        [5, '没有修好', '再修一次；也可以“先这样用”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'on:run'], 'failed'],
        [5, 'HDR 没有打开', '去显示设置里打开，或者再修一次；也可以“先这样用”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'on:run'], 'turnon'],
        [5, '外屏没有回来', '重新找一次，或者重新插拔；也可以“先这样用”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'on:run'], 'gone'],
        [5, '修复停住了', '结束这次修复；不管它，到时候自己停下', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'world:stuck']],
        [6, '结束了这次修复', '设置写回去以后，回到修复前的样子，随时能再修', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'world:stuck', 'win:stop', 'stop:go', 'on:end']],
        [5, '换成了兼容画面', '面板里点“恢复 5K60”；不管它，重新接线或开机后也会自己恢复', ['world:low', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'win:soft', 'soft:go', 'on:end', 'icon']],
        [5, '没能换成兼容画面', '重新找一次，或者重新插拔', ['world:low', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'win:soft', 'soft:go', 'on:endbad', 'icon']],
        [2, '去了 Windows 自己的窗口', '关掉它，图标一直都在', ['icon', 'settings']],
        [1, '右键菜单', 'Esc，或点别处', ['icon:menu']],
        [2, '更多', '返回，或 Esc', ['icon:menu', 'menu:more']],
        [3, '换了语言', '还在原处换回来；每种语言都写着自己的名字', ['icon:menu', 'menu:more', 'lang:other']],
        [2, '问你要不要退出', '不退出，或 Esc', ['icon:menu', 'ask:quit']],
        [3, '已经退出', '开始菜单里打开“Studio Display”，直接回到面板', ['icon:menu', 'ask:quit', 'quit:go']],
        [1, '没有接显示器', '插上自动识别，或“重新找一次”', ['world:out', 'icon']],
        [1, '修到一半拔了线', '这次修复立刻结束，插回去自动从头再来；关了自动修复，就自己点“修复”', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'world:out']],
        [1, '线接着，没有画面', '画面一来自动接着检查，也可以“重新找一次”', ['world:half', 'icon']],
        [1, '外屏没有亮着', '只亮外屏，或者两块都用，点了就亮', ['world:dark', 'icon']],
        [1, '内屏也亮着', '只亮外屏，或者两块都用；以后在“亮度键”那一行改', ['world:both', 'icon']],
        [1, '自己关了 HDR', '在“HDR”那一行再打开；修复也不会替你打开', ['world:hdroff', 'icon', 'row:hdr']],
        [1, '自己改了分辨率', '不动它就一直这样；想回 5K60，去显示设置里选，或者修一次', ['world:mode', 'icon']],
        [1, '亮度服务停了', '恢复亮度键，或者选“不用亮度键”', ['world:dead', 'icon']],
        [1, '通知', '错过也没关系，点图标一样能看到', ['world:lost', 'icon', 'ask:repair', 'repair:go', 'uac:yes', 'win:close', 'on:run'], 'reboot']
      ],
      // 第四项：正在改的新代码修好了没有。2 修好了，1 修好一半，没写就是还一样
      dead: [
        ['自动修复途中拔线', '一直停在“修复中”，不能再修。日志里最长卡了 34 个半小时', '线一断就结束这次修复，插回去自动从头再来', 2],
        ['重新插拔没有用', '再次叫你插拔。最近一个月插拔 10 次，有 5 次又回到原处', '试过的办法不再提，换成重启；都试过就明说，可以“先这样用”'],
        ['笔记本盖子合着时修复', '修复要用内屏，找不到就停，却一直叫你重新插拔。日志里有 3 次', '合着也会修。真的差内屏这一步，才写“打开笔记本的盖子”', 1],
        ['要重启才能好', '自动修复只写“重新连接”，不提重启。开着快速启动时，关机再开不算重启，也没有写', '写“重启一次 Windows”，也写明关机再开不算，按钮就在旁边', 1],
        ['还接着另一台显示器', '一直写“等待确认 XDR 外屏”，不说是另一台的原因，点修复也没用', '直接写“只留这一台显示器”，拔掉后点“再修一次”', 1],
        ['线接着，没有画面', '一直写“等待 Windows 识别外屏视频”，点修复却说没有接显示器。日志里等过 13 次，看得到结尾的 6 次都在两分钟左右等到了画面', '写明画面还没过来，可以“重新找一次”，或者重新插拔'],
        ['修复停住不动', '没有取消。多数步骤到时间会自己停，真停不下来就只能去任务管理器', '图标变色并发通知，可以结束它；不管它，再过十分钟也会自己停下'],
        ['修复时屏幕一直黑着', '事先只说“可能短暂断开”。修 HDR 时按空格也没有用，只能等', '变黑之前就写明：按住空格 2 秒会停下。修复窗口里也有同样的链接', 1],
        ['修复时碰到空格', '修 HDR 时没有反应；修别的时，碰一下就停掉修复，画面留在 2560 × 1440。没换成的话，只写一个代码', '点了会先问，或者长按 2 秒才算；面板上一直有“恢复 5K60”。没换成就写明怎么办'],
        ['自己点的修复没有成功', '标题还写着“正在恢复”，进度条停在 95% 或 97%，像是快好了；不说接下来怎么办', '色带变红，写“没有修好”，不再有百分比。下面写明现在怎样、轮到谁做什么，按钮就在旁边'],
        ['没修好，却说是你改的', '自己点的修复没有成功时，新代码会写“显示模式后来被改过”或者“HDR 后来被关闭”，图标还是绿的', '写“没有修好”。真的是你自己改的，才照你的来'],
        ['修好了，像还差一步', '标题还写着“正在恢复”，最下面叫你去 Windows 设置里打开 HDR', '写“修复完成”，下面写明好了的是哪几样'],
        ['修复程序意外退出', '一直显示“等待最终验证结果”', '写“修复中途停了”，点“再修一次”', 1],
        ['关掉修复窗口', '这个窗口再也打不开，只剩一个只能看的详情页，修完也没人告诉你', '随时关，随时再打开；修完发通知'],
        ['点通知，或者点托盘图标', '点通知、左键点图标，都没有反应；双击图标打开安装目录', '点通知打开能处理它的那个窗口，点图标打开面板'],
        ['不给 Windows 许可', '没有任何提示', '写明什么都没改，可以“再试一次”', 1],
        ['开着全屏的程序时点修复', '点了“是”也什么都不发生，没有提示', '照常开始，开始前写明屏幕会黑几次', 2],
        ['自动修复', '屏幕直接变黑，不提前说。有一次连着跑过 59 轮', '先发通知再开始；每次插上只自动修一轮，不行就等你；也可以整个关掉', 1],
        ['自动修复缺少许可', '每半小时弹一次 Windows 许可，不说为什么；菜单里只写“等待修复条件”', '“电脑”那一行写着“缺少许可”，点“给予许可”才会弹；只有真的会自动修，才写“自动”', 2],
        ['自己关掉 HDR、亮度键或截图防过曝', '亮度键和截图防过曝几秒后就被打开，HDR 在开机、唤醒、插拔或修复以后又被打开', '记住是你关的，修完也还关着，你自己点了才打开', 1],
        ['想两块屏幕一起用', '每次都被切回只亮外屏，只想用内屏也一样，修完也不还原。切四次没成就停住，也没有再试的按钮', '问你一次：“只亮外屏”，还是“两块都用”。选了就记住，修完还原，随时能改'],
        ['两块屏的亮度混在一起', '启动和重新接线时，把内屏的亮度抄到外屏上；内屏亮着时按亮度键，两块一起变', '两个控件，各有名字和数值，从不互相抄。内屏亮着，亮度键就只调内屏', 2],
        ['只用外屏时按亮度键', 'Windows 弹出的提示写的是内屏的数值，看不出外屏调到了多少', '外屏上弹出自己的提示，写着“外屏”和它真实的数值'],
        ['亮度服务起不来', '只有一个灰图标，每 20 秒悄悄重试，不说为什么', '写“按键已停”，可以恢复、看日志，或者选“不用亮度键”', 1],
        ['读不到亮度', '弹出一句错误原文，只能点“确定”；拖到一半出错，窗口自己关掉', '滑块下面写明读不到，旁边就是“再试一次”'],
        ['没有接显示器', '图标是绿的，还写着“已通过验证”', '写“尚未连接”，插上自动识别，也能重新找一次', 1],
        ['用空格换过兼容画面', '5K60 早就回来了，图标还是橙色，要再点一次修复才会变', '只看现在读到的，不看上一次留下的结果', 1],
        ['文字叫你“一键修复”', '菜单里没有这一项，它叫“恢复 XDR 原生 HDR 与 5K60”', '文字里提到哪个按钮，就和按钮上的字一样', 2],
        ['退出之后', '不问就退出，正在自动修复也不说。开始菜单里没有它，要等下次登录才回来', '退出前先问，正在修就等修好再退出；开始菜单里有入口，点了直接打开面板'],
        ['已经在运行，又启动一次', '没有反应', '直接打开面板'],
        ['打开日志', '一份 200 MB 的英文日志，用记事本打开', '只打开这一次修复的记录；要做什么，窗口里已经写明', 1]
      ],
      walk: { h: '自动走查', go: '再走一遍', going: '正在走', p: (r) => `把界面上每个能点的地方都点了一遍，外面的事也都让它发生过：${r.states} 种局面，${r.moves} 次点击。`, full: (f) => `现场跑的是外面一次出一件状况。几件一起出的完整一遍，是在上一版上跑的：${f} 种局面，结果相同。那以后改了亮度、下一步的说法和兼容画面，又补了几种情况，还没有再跑完整的一遍。`,
        ok: ['不等外面的事，只靠自己点，都能回到桌面', '从任何地方都能再打开面板', '要你处理的，都能放下，也都能继续修', '每个开关都能在同一个地方改回来', (r) => `最多按 ${r.esc} 次 Esc，所有东西都关掉`, '退出以后，都能从开始菜单回来', '同一个办法不会叫你做两遍', '退出以后什么都不会自己开始；没接显示器就不会修', '修复随时能停下，停住了会用颜色告诉你', '选了“先这样用”，就不会自己再修；兼容画面保持到重新接线或开机', '自己关掉的 HDR，不会自己又打开', '窗口写着“修复完成”，就真的好了'], bad: (n) => `有 ${n} 处不成立` }
    },

    en: {
      title: 'Dropline: Studio Display XDR tray app prototype', name: 'Dropline', nav: 'On this page', light: 'Light', dark: 'Dark', theme: 'Theme', langs: 'Language',
      desk: ['Try it', 'Click the icon at the bottom right to open the panel, right-click it for the menu. Everything underlined can be clicked. The row above the desktop plays things that happen outside the app. The last two are the brightness keys on the keyboard. The line below it always says where you are and how to get back.'],
      film: ['The repair', 'Every ending plays by itself, one after another. The order and the seconds come from real repairs on this computer, only faster. The ones marked as estimates were never recorded like this. Pick an ending, or drag the line below.'],
      pair: ['Two languages', 'The same moment, Chinese on the left, English on the right. Chinese hangs four characters. English has no vertical script, so the whole word is turned and hangs like the spine of a book. 简体中文 and English in the page margin switch the whole page.'],
      ways: ['Ways back', 'How to leave every place. Click a row and the desktop above jumps there, so you can try it.'],
      stuck: ['Where the old app got stuck', 'Found by reading the app as it was until December 2026, and its logs.', ['Before', 'What happens', 'In this design'], ['', 'Half fixed in the new code', 'Fixed in the new code'], (a, b, c) => `${a} places. The new code fixes ${c} and half fixes ${b}, once it is installed.`],
      all: ['All states', 'Panel, repair window, menu, icon and notifications. They follow the language and the theme.'],
      groups: ['Panel', 'Repair window', 'Menu', 'Tray icon', 'Notifications', 'Brightness hint of the external display'],
      world: { cap: 'Outside the app', next: 'Next repair', 'world:out': 'Unplug the cable', 'world:in': 'Plug it back in', 'world:lost': 'HDR disappears', 'world:low': 'Drops to 2560 × 1440', 'world:dead': 'Brightness service stops', 'world:hdroff': 'HDR turned off in Windows', 'world:hdron': 'HDR turned on in Windows', 'world:nolum': 'External brightness unreadable', 'world:half': 'Cable in, no picture', 'world:both': 'Laptop screen comes on too', 'world:dark': 'Win + P: laptop screen only', 'world:mode': 'You or a game changes the resolution', 'world:stuck': 'Repair hangs', 'world:perm': 'Automatic repair loses permission', 'world:wake': 'Wakes from sleep', 'key-1': 'Brightness key −', key1: 'Brightness key +' },
      films: { one: 'One round', two: 'Two rounds', replug: 'Needs replugging', reboot: 'Needs a restart', lid: 'Lid is closed', multi: 'Another display', failed: 'Not fixed', no5k: 'No 5K60', broken: 'Stops halfway', turnon: 'HDR stays off', gone: 'Display stays away' },
      pl: { group: 'Endings', play: 'Play', pause: 'Pause', track: 'Playback', run: (t, k, g) => `${g ? 'Estimated' : 'Real'} ${t} · ${k}× speed`, used: (t, g) => `${g ? 'Estimated' : 'Real'} time ${t}`, wait: 'Stops here and waits for you' },
      sys: { hint: ' (mock-up)', start: 'Start', startMenu: 'Start menu', reset: 'Start over', yes: 'Yes', no: 'No', close: 'Close', noteClose: 'Dismiss',
        uac: { repair: ['User Account Control', 'Do you want to allow this app to make changes to your device?', 'Windows PowerShell<br>Verified publisher: Microsoft Windows'], auto: ['User Account Control', 'Do you want to allow this app to make changes to your device?', 'Windows PowerShell<br>Verified publisher: Microsoft Windows'] },
        black: 'The screen is black. In a real repair this step takes about 50 seconds, black a few times.', restart: 'Windows is restarting. In real life this takes a few minutes.',
        settings: ['Windows Settings', 'Display', 'This is Windows’ own display page, with the HDR switch, the resolution and which displays to use. Close it and the icon is still at the right end of the taskbar.'], log: ['Notepad', 'Repair log', 'The log opens here as a text file. Close it and the icon is still at the right end of the taskbar.'], folder: ['File Explorer', 'Install folder', 'The install folder opens here. Close it and the icon is still at the right end of the taskbar.'] },
      foot: 'Durations come from real logs unless marked as estimates. Percentages follow the steps, clock times are examples. The Latin type is the Garamond already on the computer. The finished app ships EB Garamond.',
      state: { ok: 'All good', run: 'Repairing', replug: 'Needs replugging', reboot: 'Needs a restart', reboot2: 'Replugging failed, so restart', lid: 'Lid is closed', multi: 'Another display', failed: 'Not fixed', failed2: 'Both ways tried', no5k: '5K60 did not come back', noLum: 'Fixed, brightness unreadable', noLumOff: 'Repaired, still no brightness', back: 'Fixed by a restart', doneOff: 'Fixed, HDR stays off', backOff: 'Works again, HDR stays off', replugUsb: 'Needs replugging for USB', failedLum: 'Both ways tried, no brightness', calmLum: 'Kept as is, no brightness', dark: 'Display not lit', darkNow: 'Lighting the display', darkBad: 'Display did not light up', mode: 'Resolution changed by you', turnon: 'HDR is not on', limit: 'Automatic repair paused', gone: 'Display not back after a repair', brokenBoot: 'Windows restarted halfway', keysOff: 'Keys turned off by you', undo: 'Last steps of a repair', replug3: 'Two repairs failed, so replug', failed3: 'Both ways tried, below 5K60', wait3: 'Just unplugged, wait 3 s', back3: 'Plug it back in now', quick: 'Unplugged too briefly', cut2: 'Unplugged, repair by hand', away: 'Window open, cable out', lost2: 'HDR lost again after a repair', unread: 'State cannot be read', other: 'Repair running elsewhere', hdrbad: 'HDR did not turn on', stuckQuit: 'Quitting while it hangs', broken: 'Stopped halfway', half: 'Cable in, no picture', both: 'Laptop screen on too', use2: 'Chose “Use both”', lapBad: 'Laptop brightness unreadable', softBad: 'No fallback picture', hudSdr: 'HDR on', hudBack: 'HDR off', hudMax: 'At the end', hudBad: 'Not changed', bothBad: 'Laptop screen stayed on', low: 'Below 5K60', soft: 'Fallback picture', lost: 'HDR is gone', calm: 'Kept as is', calmLow: 'Kept as is, below 5K60', stopped: 'Brightness service stopped', out: 'No display', cut: 'Unplugged during a repair', boot: 'Just started', ask: 'Before a repair', denied: 'Permission declined', missing: 'Repair program missing', softing: 'Switching to the fallback', recheck: 'Plugged back in, checking', look: 'Just woke up, checking', first: 'After the first installation', finding: 'Looking for the display', nofind: 'Looked again, still nothing', keying: 'Bringing the keys back', keysBad: 'The keys did not come back', moving: 'Turning the laptop screen off', quit: 'Before quitting', done: 'Fixed', stuck: 'Repair hangs', ending: 'Ending a repair', halt: 'Ended by you', hdroff: 'HDR turned off by you', nolum: 'Brightness cannot be read', row: 'A row open', perm: 'No permission', act: 'Needs you', off: 'No display', calmI: 'Usable, one thing is off', fail: 'Not fixed' },
      where: {
        uac: ['Windows asks for permission', 'Choose No or press Esc to go one step back. Nothing changes.'], off: ['The app has quit', 'Click Start at the bottom left and open “Studio Display”. The icon and the panel come back.'], restart: ['Windows is restarting', 'The icon comes back by itself, and a notification tells you the result.'],
        start: ['Start menu', '“Studio Display” opens the panel. Press Esc or click elsewhere to close.'], menu2: ['Second level of the menu', 'Back or Esc goes up one level. Click elsewhere to close everything.'], menu: ['Menu', 'Click a switch to change it, click again to change it back. Esc or a click elsewhere closes the menu.'],
        ask: (no) => ['Waiting for your answer', `“${no}” or Esc goes back to the panel.`], askWin: (no) => ['Waiting for your answer', `“${no}” or Esc goes back to where you were.`], row: ['A row is open', 'Click the row again, choose “Collapse”, or press Esc.'],
        act: (t) => ['Waiting for you', `Not now? Choose “${t}”. The colour goes away, and you can repair at any time.`], out: ['The cable is out', 'Plug it back in and the check goes on. You can close the panel, the icon always shows how things are.'], half: ['Cable in, no picture', 'The check goes on by itself when the picture comes, or choose “Look again”. You can close the panel, the icon always shows how things are.'], stuck: (t) => ['The repair hangs', `“${t}” stops it. If you leave it, it stops by itself after ten more minutes (30 seconds here).`], run: ['Repairing in the background', 'You can close the panel, the repair goes on. Click the icon to come back.'], panel: ['The panel is open', 'Esc, a click elsewhere, or the icon closes it.'],
        ext: ['In a window of Windows itself', 'Close it to get back to the desktop. The icon is always at the right end of the taskbar.'], winRun: (t) => ['The repair window is open', `Close it whenever you like, the repair goes on. Click the icon, then “${t}” to open it again.`], winAct: (t) => ['The repair window waits for you', `You can close it, the icon still shows it. If you don’t want to deal with it, choose “${t}”.`], win: ['The repair window is open', 'Choose “Close”, the cross, or press Esc.'],
        dark: ['The external display is not lit', 'Choose how to use it and it lights up. You can close the panel, the icon always shows how things are.'], note: ['Desktop', 'Click the notification for the result. If you miss it, the icon shows the same.'], ending: ['Stopping', 'You can close the panel and the window. The icon and a notification tell you when it has stopped.'], bye: ['Fixed, about to quit', 'To stay, click the icon, then “Don’t quit”.'], boot: ['Checking', 'It takes a few seconds. No need to wait here.'], desk: ['Desktop', 'Click the icon for the panel, right-click for the menu.'],
        keyLap: ['The key set the laptop screen', 'While the laptop screen is on, or no external display is connected, the keys belong to the laptop. The external display has not changed.'], keyExt: ['The key set the external display', 'The hint that says “External” belongs to this app and shows its real level. The one below comes from Windows and shows the laptop, which goes back to its own level right after.'], keyBad: ['The external display did not change', 'The hint says so. The one from Windows shows the laptop.'], keyNone: ['The external display has not changed', 'The keys do not reach it now: you turned them off, or a repair or a check is running. The hint from Windows shows the laptop.']
      },
      tree: null,
      dead: [
        ['Unplugged during an automatic repair', 'Stuck on “repairing”, and no other repair can start. The longest took 34 and a half hours', 'The repair ends at once and starts over when you plug in', 2],
        ['Replugging does not help', 'Asks you to replug again. 5 of the last 10 replugs led back to the same place', 'Never repeats a way that failed. Restart comes next, and after both you can “Keep as is”'],
        ['Repair with the laptop lid closed', 'It needs the laptop screen and stops when there is none, but keeps asking you to replug. Three times in the log', 'Repairs with the lid closed too. Only when that step was missing does it say “Open the laptop lid”', 1],
        ['Only a restart helps', 'Automatic repair says “reconnect”, never “restart”. With Fast Startup on, shutting down and starting again does not count, and nothing says so', 'Says “Restart Windows once” and that shutting down is not enough, with the button next to it', 1],
        ['Another display connected', 'Waits “to confirm the XDR” for ever, never says that the other display is the reason, and Repair does not help', 'Says “Keep only this display”. Unplug the other one, then “Repair again”', 1],
        ['Cable in, no picture', 'Waits for the picture, and Repair says no display is connected. 13 waits in the log. For 6 it shows the end: the picture came within about two minutes', 'Says that the picture is not here yet. “Look again”, or replug'],
        ['Repair hangs', 'No way to cancel. Most steps end after a time limit, but if one really hangs, only Task Manager helps', 'The icon changes and a notification comes. You can end it. If you leave it, it stops by itself after ten more minutes'],
        ['The screen stays black during a repair', 'It only says that the display “may disconnect briefly”. While HDR is being repaired, Space does nothing either', 'Says it before the screen goes black: hold Space for two seconds to stop. The repair window has the same link', 1],
        ['Space pressed during a repair', 'Nothing while HDR is being repaired. In any other repair it stops everything without asking and leaves 2560 × 1440. If that fails, all you see is a code', 'A click asks first, the key needs two seconds. “Back to 5K60” stays in the panel. If it fails, it says what to do'],
        ['A repair that you started fails', 'The title still says “Restoring”, and the bar stops at 95% or 97% as if it were almost done. Not a word on what to do next', 'The band turns red and says “Not fixed”, without a percentage. Below it: how things are, whose turn it is, and the button for it'],
        ['Not fixed, but it says that you changed it', 'When a repair that you started fails, the new code says that the display mode was changed or that HDR was turned off. The icon stays green', 'Says “Not fixed”. Only a change that you really made is treated as yours'],
        ['A repair works, but looks unfinished', 'The title still says “Restoring”, and the last line tells you to turn on HDR in Windows Settings', 'Says “Fixed” and names what works again'],
        ['Repair crashes', 'Waits for a final result for ever', 'Says “The repair stopped halfway” and offers “Repair again”', 1],
        ['Repair window closed', 'It cannot be opened again, only a read-only page is left, and nobody tells you the result', 'Close and open it at any time. A notification brings the result'],
        ['Clicking the notification or the icon', 'Nothing happens. A double-click on the icon opens the program folder', 'The notification opens the window that can deal with it, the icon opens the panel'],
        ['Windows permission declined', 'No message at all', 'Says that nothing changed and offers “Try again”', 1],
        ['Repair chosen while a full-screen app is open', 'You choose Yes, nothing happens, and nothing is said', 'Starts as usual, and says before that the screen will go black a few times', 2],
        ['Automatic repair', 'The screen goes black without warning. Once it ran 59 rounds in a row', 'A notification comes first. One round of repairs per connection, then it waits for you. It can be turned off', 1],
        ['Automatic repair without permission', 'Windows asks every half hour without a reason. The menu only says it is waiting', 'The “Computer” row says “No permission”. Windows asks only after you choose “Allow”. “By itself” is only written when it is true', 2],
        ['HDR, brightness keys or screenshot guard turned off by you', 'The keys and the guard are back after a few seconds, HDR after the next start, wake-up, replug or repair', 'Remembers your choice, also after a repair. Only you turn it on again', 1],
        ['Using both screens', 'Switched back to the external display every time, also by a repair, and also when you only want the laptop screen. After four failed switches it just stops, with no way to try again', 'Asks once: “External only” or “Use both”. It remembers, puts both back after a repair, and you can change it at any time'],
        ['The brightness of both screens is mixed up', 'At the start and after replugging, the laptop’s level is copied to the external display. While the laptop screen is on, a brightness key changes both', 'Two controls, each with its own name and value, never copied. While the laptop screen is on, the keys set only the laptop', 2],
        ['Brightness keys with only the external display on', 'The hint from Windows shows the laptop’s level, so you cannot see how bright the external display is', 'The external display shows its own hint, with its name and its real level'],
        ['Brightness service does not start', 'Only a grey icon and a silent retry every 20 seconds, without a reason', 'Says so. “Bring the keys back”, read the log, or “Leave them off”', 1],
        ['Brightness cannot be read', 'Shows the raw error and only offers OK. If it fails while you drag, the window closes itself', 'Says so under the slider, with “Try again” next to it'],
        ['No display connected', 'A green icon that still says “verified”', 'Says “No display”. Found by itself, or “Look again”', 1],
        ['After the fallback picture from Space', '5K60 has long been back, but the icon stays orange until you choose Repair once more', 'Only looks at what it reads now, not at the last result', 1],
        ['The text says “one-click repair”', 'The menu has no such entry. It is called “Restore XDR native HDR and 5K60” there', 'A text that names a button uses the words on that button', 2],
        ['After quitting', 'It quits without asking, even while a repair runs. It is not in the Start menu and only comes back at the next sign-in', 'Asks before it quits, and finishes a running repair first. The Start menu opens the panel'],
        ['Started while already running', 'Nothing happens', 'Opens the panel'],
        ['Opening the log', 'A 200 MB log in English opens in Notepad', 'Opens only the record of this repair. What to do is already in the window', 1]
      ],
      walk: { h: 'Automatic walk', go: 'Walk again', going: 'Walking', p: (r) => `Clicked everything that can be clicked, with everything outside the app happening too: ${r.states} situations, ${r.moves} clicks.`, full: (f) => `This live run lets one thing go wrong outside at a time. The complete run, with everything combined, was done with the previous version: ${f} situations, same result. The brightness controls, the next steps and the fallback picture have changed since, a few situations were added, and the complete run has not been repeated.`,
        ok: ['Your own clicks always lead back to the desktop, without waiting for anything outside', 'The panel can be opened from anywhere', 'Whatever needs you can be set aside, and repaired later', 'Every switch can be changed back in the same place', (r) => `Esc closes everything in ${r.esc} presses at most`, 'After quitting, the Start menu always brings it back', 'You are never asked to do the same thing twice', 'Nothing starts by itself after quitting, and nothing is repaired without a display', 'A repair can be ended at any time, and one that hangs shows its colour', 'After “Keep as is”, no repair starts by itself. The fallback picture stays until you replug or restart', 'HDR that you turned off never turns itself on again', 'When the window says “Fixed”, it is true'], bad: (n) => `Fails in ${n} places` }
    }
  };
  const E = [['Desktop', 'Click the icon for the panel, right-click for the menu'], ['Panel', 'Esc, a click elsewhere, or the icon again'], ['A row open', 'Collapse, click the row again, or Esc'], ['Asked to repair', 'Not now, or Esc'], ['Windows asks for permission', 'No: nothing changed, you are still at the same step. It does not ask when the tray already runs as administrator'], ['Repair window', 'Close it at any time, the repair goes on. “End this repair” or holding Space for two seconds stops it'], ['Fixed', 'Close'], ['Needs replugging', 'Checks by itself when plugged in. If that fails, restart comes next. Or “Keep as is”'], ['Needs a restart', 'Checks by itself afterwards. If that fails, it says so. Or “Keep as is”'], ['Lid is closed', 'Open it and repair again. Or “Keep as is”'], ['Not fixed', 'Repair again. Or “Keep as is”'], ['HDR did not turn on', 'Turn it on in Display settings, or repair again. Or “Keep as is”'], ['Display not back', '“Look again”, or replug the cable. Or “Keep as is”'], ['Repair hangs', 'End this repair. If you leave it, it stops by itself'], ['Repair ended', 'The settings go back, then everything is as before the repair. Repair again at any time'], ['Fallback picture', '“Back to 5K60” in the panel. If you leave it, 5K60 comes back after replugging or a restart'], ['No fallback picture', '“Look again”, or replug the cable'], ['In a window of Windows itself', 'Close it. The icon never goes away'], ['Menu', 'Esc, or a click elsewhere'], ['More', 'Back, or Esc'], ['Language changed', 'Change it back in the same place. Each language is written in its own name'], ['Asked to quit', 'Stay, or Esc'], ['The app has quit', 'Open “Studio Display” from the Start menu. The panel is back'], ['No display connected', 'Found by itself when plugged in, or “Look again”'], ['Unplugged during a repair', 'The repair ends at once and starts over when you plug in. With automatic repair off, choose “Repair”'], ['Cable in, no picture', 'The check goes on by itself when the picture comes, or “Look again”'], ['Display not lit', '“External only” or “Use both” lights it up'], ['Laptop screen on too', '“External only”, or “Use both”. Change it later in the “Brightness keys” row'], ['HDR turned off by you', 'Turn it on again in the “HDR” row. A repair does not turn it on for you'], ['Resolution changed by you', 'It stays until you change it. For 5K60, choose it in Display settings, or repair once'], ['Brightness service stopped', 'Bring the keys back, or choose “Leave them off”'], ['Notification', 'If you miss it, the icon shows the same']];
  S.P.en.tree = S.P.zh.tree.map((r, i) => [r[0], ...E[i], ...r.slice(3)]);

  // 现在在哪、怎么退回去。桌面下面那一行字就是它
  S.where = (a) => {
    const W = S.P[a.lang].where, k = S.kind(a), B = S.T[a.lang].btn, need = ['act', 'fail'].includes(S.tone(a, k)) || (k === 'plain' && !a.calm);
    if (a.busy === 'restart') return W.restart; if (a.uac) return W.uac; if (a.start) return W.start; if (a.app === 'off') return W.off;
    if (a.menu === 2) return W.menu2; if (a.menu) return W.menu;
    const out = a.cable !== 'in', hung = k === 'run' && a.stuck && !a.ending;
    if (a.panel) { const q = S.panelModel(a).ask; return q ? W.ask(q.no.label) : a.row ? W.row : a.busy === 'bye' ? W.bye : a.ending ? W.ending : hung ? W.stuck(B.stop) : k === 'run' ? W.run : need ? W.act(B.accept) : W.panel; }
    if (a.ext) return W.ext;
    if (a.win) { const m = S.winModel(a); return m.asking ? W.askWin(m.second.label) : a.busy === 'bye' ? W.bye : a.ending ? W.ending : hung ? W.stuck(B.stop) : out ? (a.miss === 'nopic' ? W.winAct(B.accept) : W[{ half: 'half', dark: 'dark' }[a.cable] || 'out']) : k === 'run' ? W.winRun(B.steps) : need ? W.winAct(B.accept) : W.win; }
    return a.note ? W.note : a.busy === 'bye' ? W.bye : a.ending ? W.ending : hung ? W.stuck(B.stop) : k === 'run' ? W.run : k === 'boot' ? W.boot : W.desk;
  };
})();
