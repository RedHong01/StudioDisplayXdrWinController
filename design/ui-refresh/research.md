# 界面调研：Studio Display XDR 托盘工具

2026-12-30。参考图只留在本机，不在仓库里。

## 先看结论

1. **把主入口从右键菜单换成左键面板。** 查到的亮度工具都是点一下图标，面板贴着任务栏弹出，滑块就在里面。现在的滑块藏在两层菜单里，当前亮度也看不到。右键菜单留着，只放少数命令。
2. **"坏在哪一段、该谁动手"是同类都没做好的事，也是这个工具最该做好的事。** 第三方亮度工具遇到不响应的显示器，多半直接不显示。最好的样板反而来自系统界面：Windows 11 网络疑难解答的链路图，和 USB 通知里"换个接口试试"这种直接说动作的写法。
3. **"等你动手"要和"出错了"分开。** 5K60 正常、HDR 需要重新插拔，这不是故障画面。先说动作，再说原因，并说清楚现在还能正常用什么。
4. **颜色只留给需要你注意的那一件事。** 这来自作品集网站：整站是纸和墨，只有被打开的作品有一条自己的颜色。搬到这里就是：正常时没有颜色，需要你动手时才出现一条橙色。
5. **WPF 可以在自带的 PowerShell 5.1 里做出来，不用装任何运行时。** 已实测，第一次打开约 0.2 秒，之后刷新约 10 毫秒。代价是托盘进程常驻内存多约 60 MB。

## 现有界面的问题

以下来自读代码，没有运行过程序。看的是调研时的版本，代码后来改了很多；现在还剩哪些问题，见原型里“旧界面会卡住的地方”。

| 问题 | 在哪里 | 影响 |
|---|---|---|
| 看不到当前亮度，滑块在两层菜单下面 | `StudioDisplayManager.ps1` 菜单 3271–3337，`Show-StudioDisplayHdrSdrBrightness` | 最常用的操作最难找 |
| HDR 关着时，滑块窗口只弹一个提示框 | 同上 | 这时硬件亮度其实可以调 |
| 显示器没连接时没有自己的状态，会显示"亮度运行；外屏监控中"和绿色图标 | `$updateUi` 3339–3434 | 看起来一切正常 |
| HDR 不可用写成"HDR gate 退避中" | 同上 | 看不出要重新插拔或重启 |
| 有两个长得不一样的进度窗口 | `Show-StudioDisplayRepairProgress.ps1` | 同一件事两种说法 |
| 说明靠长消息框，全是术语 | `Show-StudioDisplayHdrBrightnessContext` | 不好读，也不能边看边调 |
| 没有深色模式；高缩放下窗口被系统拉伸，字会糊 | `powershell.exe` 没有声明 DPI 感知 | 在 5K 屏上尤其明显 |
| 图标提示是英文，每次启动都弹气泡 | `New-StatusIcon` 附近 | 和中文界面不一致，也打扰 |

## 参考的产品和界面

### 亮度与音量类托盘工具

**Twinkle Tray**：[项目页](https://github.com/xanderfrangos/twinkle-tray)，图 `twinkle-tray-w11.jpg`、`twinkle-tray-comparison.jpg`
- 借鉴：面板贴右下角，每行是名称、细滑块、右侧大数字。1.17 起为 HDR 屏单独加了一条"SDR"滑块，说明把两种亮度分开是对的。
- 不照搬：只有一排滑块，没有任何健康状态。

**Monitorian**：[项目页](https://github.com/emoacht/Monitorian)，图 `monitorian-main.png`、`monitorian-keys.png`
- 借鉴：面板极小，滑块手柄大，方向键、滚轮、触控板都能调。
- 不照搬：不响应的显示器直接不显示，用户不知道发生了什么。

**EarTrumpet**：[项目页](https://github.com/File-New-Project/EarTrumpet)，图 `eartrumpet-hero.gif`
- 借鉴：同样是 WPF。面板在启动时建好并隐藏，点击时只是显示出来，所以打开很快。
- 不照搬：按应用展开的多层列表，这里只有一台显示器，用不上。

**PowerToys Power Display**：[官方文档](https://learn.microsoft.com/en-us/windows/powertoys/power-display)，图 `powertoys-powerdisplay.png`、`powertoys-profiles.png`
- 借鉴：Esc 关闭，滚轮每格默认 5，拖动结束才写入硬件，有风险的操作先确认。
- 不照搬：滑块旁没有数字；对不支持的显示器也没有专门说明。

**BetterDisplay 5（macOS）**：[官网](https://betterdisplay.pro)，图 `betterdisplay-5-menu.png`（截图里正好就是 Studio Display XDR）
- 借鉴：滑块上方一行写清"在调什么"，右侧同时给尼特和百分比。
- 不照搬：菜单项太多，普通用户很难找到该点哪个。

**MonitorControl（macOS）**：[项目页](https://github.com/MonitorControl/MonitorControl)，图 `monitorcontrol-menu.png`
- 借鉴：滑块很粗，容易拖中；底部只有几个小图标。
- 不照搬：图标放在滑轨里，低亮度时会被盖住。

**Lunar（macOS）**：[官网](https://lunar.fyi)，图 `lunar-menu-density.png`、`lunar-display-page.png`
- 借鉴：直接标出当前用的是硬件调光还是软件调光。
- 不照搬：红色电源按钮压在名称上，容易误点。

### 状态、修复和进度类界面

**Windows 11 快速设置**：[介绍](https://digitalcitizen.life/windows-11-quick-settings)，图 `windows11-quick-settings.png`
- 借鉴：滑块固定在下方同一位置；底栏一条，放设置入口。
- 不照搬：方块开关适合十几个开关，这里真正能切换的只有两三个。

**Windows 11 获取帮助（网络疑难解答）**：[图文](https://www.computerworld.com/article/1611828/windows-11-troubleshooting-get-help-app.html)，图 `windows11-get-help-network.jpg`
- 借鉴：电脑—接口—互联网的链路图，一眼看出断在哪；建议按顺序排，每条带一个按钮，并提前说"可能要等一会儿"。
- 不照搬：要先回答一串问题才给结果。

**macOS 磁盘工具"急救"**：[图文](https://eclecticlight.co/2023/10/10/how-to-check-and-repair-storage-in-disk-utility/)，图 `disk-utility-03.jpg`（成功）、`disk-utility-04.jpg`（失败）、`disk-utility-06.jpg`（深色）
- 借鉴：标题、进度条、一句话状态，详细日志默认收起。
- 不照搬：失败时只说失败，不说下一步。

**Tailscale Windows 客户端**：[2026-12 更新说明](https://tailscale.com/blog/windows-gui-features-1106)，图 `tailscale-windows-main.png`
- 借鉴：刚从托盘菜单改成窗口，理由是菜单里能改的设置太少；右键菜单保留。和这里的处境几乎一样。
- 不照搬：它随安装包带上 Windows App SDK，这正是我们要避免的新增依赖。

**Windows 11 USB4 页面与 USB 通知**：[介绍](https://techcommunity.microsoft.com/blog/microsoftusbblog/discover-usb-settings-and-notifications-in-windows-11/4387341)、[通知文案](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/usb-type-c-troubleshooting-notifications)，图 `windows11-usb4-page.png`
- 借鉴：通知直接说动作；详情页有"复制"和"上次更新时间"，方便排查。
- 不照搬：把协议名和编号摆在最前面。

## 三个重点

**面板怎么排。** 从上到下是：现在好不好、最常用的滑块、其他状态、少量命令。异常时，"好不好"那一格要写出动作，并且比滑块更显眼。滑块旁必须有数字，并写明在调哪种亮度。HDR 开着时调的是 Windows 的 SDR 内容亮度，关着时调的是显示器背光，两者不能混着写。外屏和内屏也不能混：两块屏各有自己的名字、数和滑块，不合成一个“亮度”。

**长操作怎么表达。** 四种情况分开画：

| 情况 | 用户要做的 | 界面 |
|---|---|---|
| 正在修复 | 等 | 进度、当前阶段一句话、提醒屏幕会黑几秒 |
| 等你动手 | 重新插拔或重启 | 先写动作；说明 5K60 还能用；插好后自动复查 |
| 没修好 | 决定再试还是看日志 | 说清哪项没过、哪项已经好了，给下一步按钮 |
| 修好了 | 不用做什么 | 短暂提示，然后回到普通状态 |

**深色、高缩放、键盘。** 深色跟随系统。面板按每显示器 DPI 绘制。左键打开，Esc 关闭，方向键每次 5%，与现有亮度键一致。所有状态都有文字，不只靠颜色。微软建议正文最小 12 px。

## 作品集网站里能用的东西

以下数值直接读自网站样式表。

| 元素 | 网站上的样子 | 在这个工具里可以是 |
|---|---|---|
| 纸和墨 | 纸 `#F8F7F5`，正文 `#454545`，横线和强调 `#001122` | 浅色主题。网站没有深色，我用对调的办法延伸：`#001122` 做底，纸色做字 |
| 作品色带 | 打开一个作品，出现一条它自己的颜色，其余退成黑白 | 只有需要你动手、没修好、刚修好时才出现颜色 |
| 刊头 | 左边 2×2 的"刹那繁紅"，右边五行右对齐导航，下面一条横线 | 左边四个字的状态，右边五个入口 |
| 压在横线上的大斜体 *Resume* | 字把线截断 | 横线是滑轨或进度，数字压在线上移动 |
| 抖点 | 未选中的作品变成 3 px 格子的 1-bit 图 | 点的疏密就是亮度；"没显影"就是没修好 |
| Hohhot 字体 | 蒙古文的词挂在一条竖线上 | 信号从电脑走到亮度，全挂在一条线上，断在哪就断在哪 |
| Courier 小注 | 作品类型在左，日期在右 | 时间、百分比、分辨率 |
| 14 px 方块光标 | 反色显示 | 滑块手柄、焦点、托盘图标 |
| 动效 | `cubic-bezier(.16,1,.3,1)`，横线从中间向两边展开 | 沿用曲线，但只在面板打开时播放一次 |

有三样**不搬**：导航淡到 28% 的做法（正文对比度不够，改成 66%）；每次都逐字打出的文字（天天用会烦）；大面积抖点动画（常驻工具不该占显卡）。

## 能不能用自带的能力做

在这台电脑上用屏幕外的窗口测过，没有动显示器。

| 项目 | 结果 |
|---|---|
| 每显示器 DPI（PMv2） | 可以，但要在建任何窗口之前设置，而且加载 WPF 之前还要把 `Switch.System.Windows.DoNotScaleForDpiChanges` 设成假。只做前一半，画面换到另一块屏上时窗口大小不会跟着变 |
| 首次准备面板（解析界面、建窗口、首次排版） | 合计约 160–260 ms |
| 之后刷新一次内容 | 约 10–14 ms |
| 直角窗口、深色标题栏、系统背景材质 | 系统都接受（本机版本 26300） |
| 思源宋体（Noto Serif SC）400 与 600 | 渲染正确，随 Windows 11 自带 |
| 生成一张 120×68 的抖点图 | 约 0.1 ms，另有一次约 125 ms 的编译 |
| 内存 | 改用软件渲染，打开过面板以后多约 60 MB（79 到 138 MB），打开一样流畅；默认的硬件渲染多 190–200 MB。软件渲染也不依赖显卡驱动，修复时正好要重启显示设备 |
| 键盘 | 托盘的 WinForms 消息循环会吞掉 Esc、Enter、Tab 和方向键，每个 WPF 窗口都要先调用 `ElementHost.EnableModelessKeyboardInterop` |
| 柔和的阴影 | 自带的 `DropShadowEffect` 会让打开的动效一卡一卡；先模糊成一张图再拉伸，效果相同，也流畅 |

内存是主要代价。建议托盘启动后空闲时再加载面板，关掉后停掉全部计时器。

**字体。** 作品集网站用的 EB Garamond 和 Courier Prime 不是 Windows 自带的。两者都是 OFL 许可，可以随程序分发。现在都在仓库的 `fonts\` 里，下面是调研时查到的大小：

| 文件 | 来源 | 大小 |
|---|---|---|
| `EBGaramond-Regular.ttf` | github.com/octaviopardo/EBGaramond12 | 613 KB |
| `EBGaramond-SemiBold.ttf` | 同上 | 671 KB |
| `CourierPrime-Regular.ttf` | github.com/google/fonts（ofl/courierprime） | 70 KB |

初稿里的英文大字还是斜体。它不好认，定稿的英文改成了正体，所以不再需要斜体那一个文件（588 KB）。

不加也能做：西文退回 Windows 自带的 Sitka Banner，小注退回 Courier New。初稿里显示的是电脑上已装的 Garamond，它是商业字体，不能随程序分发。

**备选技术。**

| 方案 | 好处 | 代价 |
|---|---|---|
| **WPF（建议）** | 不新增运行时；排版、缩放、读屏支持都现成 | 多约 60 MB 内存 |
| 只用 WinForms 自绘 | 几乎不加内存 | 滑块、焦点、读屏支持都要自己写，细节难做到位 |
| WinUI 3 | 最像 Windows 11 原生 | 要随程序带 Windows App SDK，还要从脚本改成编译的程序 |
| WebView2 | 可以直接用 HTML 稿 | 常驻一组浏览器进程，内存通常比 WPF 更高（没有实测） |

## 还没验证的

- HDR 开启时面板颜色是否准确，要等真正实现时看。
- 100% 缩放的普通屏上，12–13 px 的宋体会偏细，规格里要给后备字体。
- 没有在旧版 Windows 11 或 Windows 10 上测过；思源宋体在旧版本上可能没有。
