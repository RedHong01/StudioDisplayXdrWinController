/* Every word in the set, in both languages. The two sides say the same thing. */

/* The name of the work. A short name cannot simply be put here: this one fills the whole line everywhere, so the line has to be laid out anew (kit.js, flats.js).
   NAME_EM is how wide the name is set, in ems: Edge spreads the letters to exactly this width. */
const NAME = 'Studio Display XDR Win Controller', NAME_EM = 14.62;
const REPO = 'github.com/RedHong01/StudioDisplayXdrWinController';

const WORDS = {
  zh: {
    rows: { pc: '电脑', cable: '线', picture: '画面', hdr: 'HDR', keys: '按键' },
    ext: '外屏', lap: '内屏',
    free: '免费、开源，MIT 许可',
    apart: 'Studio Display XDR 是 Apple 的产品，本工具与 Apple 无关。',
    poster: {
      pc: ['Windows 11 上的托盘小工具，', '目前只在一台电脑上验证过。'],
      cable: ['给笔记本外接的', 'Apple Studio Display XDR 用。'],
      picture: ['插上显示器，或者电脑醒来以后，', '没有 5K60，就自动去修。', '修的时候，屏幕会黑一会儿。'],
      hdr: ['没有 HDR，', '也自动去修。', '开着的时候，', '截图的亮度和颜色', '也是对的。'],
      keys: ['只亮外屏时，亮度键直接调外屏，', '每按一下 5%。', '内屏有自己的亮度，互不影响。'],
    },
    /* the advertisement: fewer and larger words, to be read on a phone */
    ad: {
      picture: ['插上或醒来以后，', '没有 5K60，', '就自动去修。'],
      hdr: ['没了，', '也自动', '去修。'],
      keys: ['只亮外屏时，', '亮度键直接调它，', '每按一下 5%。'],
      what: 'Windows 11 托盘小工具。免费、开源，在 GitHub 上。',
      whatShort: 'Windows 11 托盘小工具，免费、开源',
      small: ['给笔记本外接的 Apple Studio Display XDR 用，目前只在一台电脑上验证过。', 'Studio Display XDR 是 Apple 的产品，本工具与 Apple 无关。'],
      wide: ['HDR 没回来，', '自动去修。'],
    },
    share: 'Windows 11 上的托盘小工具，免费、开源',
  },
  en: {
    rows: { pc: 'PC', cable: 'Cable', picture: 'Picture', hdr: 'HDR', keys: 'Keys' },
    ext: 'External', lap: 'Laptop',
    free: 'Free and open source, MIT License',
    apart: 'Studio Display XDR is an Apple product. This tool is not affiliated with Apple.',
    poster: {
      pc: ['A tray app for Windows 11.', 'So far tested on', 'one computer.'],
      cable: ['For a laptop with an', 'Apple Studio Display XDR.'],
      picture: ['Plug in the display or', 'wake the computer.', 'No 5K60? A repair starts', 'by itself. The screen', 'goes black for a while.'],
      hdr: ['No HDR? The same', 'repair starts.', 'With HDR on,', 'screenshots keep', 'the right brightness', 'and color.'],
      keys: ['With only the external', 'display on, the brightness', 'keys set it, 5% a press.', 'The laptop screen keeps', 'its own brightness.'],
    },
    ad: {
      picture: ['Plug in or wake', 'up. No 5K60?', 'A repair starts', 'by itself.'],
      hdr: ['No HDR?', 'The same', 'repair.'],
      keys: ['With only the', 'external display', 'on, the keys set', 'it, 5% a press.'],
      what: 'A tray app for Windows 11. Free and open source on GitHub.',
      whatShort: 'A free, open-source tray app for Windows 11',
      small: ['For a laptop with an Apple Studio Display XDR. So far tested on one computer.', 'Studio Display XDR is an Apple product. This tool is not affiliated with Apple.'],
      wide: ['HDR not back?', 'A repair starts', 'by itself.'],
    },
    share: 'A free, open-source tray app for Windows 11',
  },
};

/* The project page on the website: [English, 中文], in the form of its src/project-pages.js and by its rules: at most 180 English words
   a page, 48 a paragraph, four facts. The pictures are in page.js. */
const PAGE = {
  path: '/studio-display-xdr-win-controller', title: NAME, subtitle: 'Windows Tray App',
  summary: 'A tray app for an Apple Studio Display XDR on Windows.',
  intro: ['A tray app for Windows 11. It makes an Apple Studio Display XDR work well with the laptop it is plugged into.', 'Windows 11 上的托盘小工具，让笔记本外接的 Apple Studio Display XDR 好用起来。'],
  facts: [['For', 'Apple Studio Display XDR'], ['System', 'Windows 11, so far tested on one computer'], ['Price', 'Free and open source, MIT License'], ['Download', 'GitHub', `https://${REPO}`]],
  sections: [
    { title: ['The break shows what to fix', '断在哪里，就修哪里'],
      text: ['One line hangs from the computer, passes the cable, the picture, HDR and the keys, and turns into the brightness slider of the external display.', '一根线从电脑挂下来，经过线、画面、HDR 和按键，拐个弯，就是外屏的亮度滑块。'],
      pictures: [['panel-ok', 6, 'The panel when all is well, in Chinese and in English'], ['panel-lost', 6, 'The panel when HDR is gone: the line is broken at that row']] },
    { title: ['It starts the repair itself', '自己开始修'],
      text: ['Plug in the display or wake the computer. If 5K60 or HDR is missing, a repair starts by itself, and the screen is black for a while. It does not always work. Then the panel says what to do next.', '插上显示器，或者电脑醒来以后，没有 5K60 或者 HDR，就自动开始修，屏幕会黑一会儿。不是每次都修得好。没修好，面板会写明下一步做什么。'],
      pictures: [['repair-1', 4, 'The external display: the row HDR has slipped', ['No HDR', '没有 HDR']], ['repair-2', 4, 'The external display is black', ['Black for a while', '黑一会儿']], ['repair-3', 4, 'The external display: 5K60 and HDR stand in line', ['Back again', '回来了']]], rows: true },
    { title: ['Each screen has its own level', '两块屏，各管各的'],
      text: ['With only the external display on, the brightness keys set it, 5% a press. The laptop screen keeps its own brightness.', '只亮外屏时，亮度键直接调外屏，每按一下 5%。内屏有自己的亮度，互不影响。'],
      pictures: [['levels', 12, 'Four presses: the external display goes from 52% to 72%, the laptop screen stays at 70%', ['Left, the external display; right, the laptop screen, off', '左边是外屏，右边是没亮着的内屏']]] },
    { title: ['Screenshots look like the screen', '截图和屏幕上一样'],
      text: ['With HDR on, screenshots that you copy keep the right brightness and color.', 'HDR 开着，复制下来的截图，亮度和颜色也是对的。'],
      pictures: [['screenshot', 12, 'A piece taken out of the external display has the colors it has there']], note: [WORDS.en.apart, WORDS.zh.apart] },
  ],
};
