/* Every word on the posters, in both languages. The two sides say the same thing. A list is a text with its line breaks,
   and an empty string in it is half a line of space. */
const NAME = 'Studio Display XDR Win Controller';
const REPO = 'github.com/RedHong01/StudioDisplayXdrWinController';
const WORDS = {
  zh: {
    free: '免费、开源，MIT 许可',
    apart: 'Studio Display XDR 是 Apple 的产品，本工具与 Apple 无关。',
    ext: '外屏', lap: '内屏',
    a: {
      rows: ['电脑', '线', '画面', 'HDR', '按键'],
      notes: [
        ['Windows 11 上的托盘小工具，', '目前只在一台电脑上验证过。'],
        ['给笔记本外接的', 'Apple Studio Display XDR 用。'],
        ['插上显示器，或者电脑醒来以后，', '自动把 5K60 找回来。', '修的时候，屏幕会黑一会儿。'],
        ['HDR 掉了，', '也自动找回来。', '开着的时候，', '截图的亮度和颜色', '也是对的。'],
        ['只亮外屏时，亮度键直接调外屏，', '每按一下 5%。', '内屏有自己的亮度，互不影响。'],
      ],
    },
    b: {
      left: ['Windows 11 上的托盘小工具，', '给笔记本外接的', 'Apple Studio Display XDR 用。', '目前只在一台电脑上验证过。', '', '只亮外屏时，键盘的亮度键直接调外屏，', '每按一下 5%，二十下从最暗到最亮。', '内屏有自己的亮度，两块屏互不影响。'],
      right: ['插上显示器，或者电脑醒来以后，', '自动把 5K60 和 HDR 找回来。', '修的时候，屏幕会黑一会儿。', '', 'HDR 开着时，', '截图的亮度和颜色也是对的。'],
      still: '还是 70%',
    },
    c: {
      words: ['黑', '一', '会', '儿'],
      story: ['插上显示器，或者电脑醒来以后，', '自动把 5K60 和 HDR 找回来。', '修的时候，屏幕会黑一会儿。'],
      more: ['Windows 11 上的托盘小工具，', '给笔记本外接的 Apple Studio Display XDR 用。', '只亮外屏时，亮度键直接调外屏，每下 5%。', '内屏有自己的亮度，两块屏互不影响。', 'HDR 开着时，截图的亮度和颜色也是对的。', '目前只在一台电脑上验证过。'],
    },
  },
  en: {
    free: 'Free and open source, MIT License',
    apart: 'Studio Display XDR is an Apple product. This tool is not affiliated with Apple.',
    ext: 'External', lap: 'Laptop',
    a: {
      rows: ['PC', 'Cable', 'Picture', 'HDR', 'Keys'],
      notes: [
        ['A tray app for Windows 11.', 'So far tested on', 'one computer.'],
        ['For a laptop with an', 'Apple Studio Display XDR.'],
        ['Plug in the display or', 'wake the computer: 5K60', 'comes back by itself.', 'The screen goes black', 'for a while.'],
        ['When HDR drops out,', 'it comes back too.', 'With HDR on,', 'screenshots keep', 'the right brightness', 'and colour.'],
        ['With only the external', 'display on, the brightness', 'keys set it, 5% a press.', 'The laptop screen keeps', 'its own brightness.'],
      ],
    },
    b: {
      left: ['A Windows 11 tray app for a laptop', 'with an Apple Studio Display XDR.', 'So far tested on one computer.', '', 'With only the external display on, the', 'brightness keys set it directly, 5% a press:', 'twenty from darkest to brightest.', 'The laptop screen keeps its own brightness.', 'Neither changes the other.'],
      right: ['Plug in the display or wake', 'the computer, and 5K60 and HDR', 'come back by themselves.', 'The screen goes black for a while.', '', 'With HDR on, screenshots keep', 'the right brightness and colour.'],
      still: 'Still 70%',
    },
    c: {
      words: ['Black', 'for a', 'while'],
      story: ['Plug in the display or wake the computer,', 'and 5K60 and HDR come back by themselves.', 'The screen goes black for a while.'],
      more: ['A Windows 11 tray app for a laptop', 'with an Apple Studio Display XDR.', 'With only the external display on,', 'the brightness keys set it, 5% a press.', 'The laptop screen keeps its own brightness.', 'With HDR on, screenshots keep', 'the right brightness and colour.', 'So far tested on one computer.'],
    },
  },
};
