# 悬线 / Dropline：海报和物料

这套物料用的是小工具的新名字：中文「悬线」，英文 Dropline。安装程序也叫这个名字。GitHub 沿用现有的仓库，网址不变；说明书的标题仍是全名 Studio Display XDR Win Controller。

双击 `index.html` 就能看到全部：海报和广告自己会播，中文、英文各一份，左边可以换语言、暂停。两分钟没人碰它会自己歇着，动一下鼠标接着播。成品都在 `export\`，可以直接用；`source\` 是能改的源文件。

## 每个文件用在哪里

文件名里的 `zh` 是中文，`en` 是英文。

| 文件（在 `export\` 里） | 大小 | 用在哪里 |
|---|---|---|
| `poster\poster-*.png` | 3200 × 4800 | 海报大图，存档或放大 |
| `poster\poster-*-web.png` | 1600 × 2400 | 网站项目页 |
| `poster\poster-*.pdf` | 24 × 36 英寸 | 印刷。字形都在文件里，换电脑也不会变 |
| `poster\poster-*.mp4` | 1200 × 1800，11 秒 | 会动的海报。首尾都是静止的那张，循环看不出接缝 |
| `ads\feed-4x5-*.png`、`.mp4` | 1440 × 1800，视频 11 秒 | Instagram 信息流、朋友圈 |
| `ads\story-9x16-*.png`、`.mp4` | 1440 × 2560，视频 11 秒 | Instagram 快拍和 Reels |
| `ads\tall-3x4-*.png` | 1440 × 1920 | 小红书 |
| `ads\square-1x1-*.png` | 1440 × 1440 | 方图；公众号的小封面 |
| `ads\article-cover-*.png` | 1800 × 766 | 公众号大封面 |
| `website\cover.png` | 2560 × 1440 | 网站卡片封面的原图，中英共用，只写英文名 |
| `website\cover-web.png` | 1280 × 720 | 网站上用的封面 |
| `website\wordmark.svg` | 709 × 195，可任意缩放 | 作品名的字标（`titleLogo`），已转成轮廓 |
| `website\share-*.png` | 1200 × 630 | 分享链接时的图 |
| `website\page\panel-ok.png` | 2304 × 1344 | 项目页：面板，一切正常 |
| `website\page\panel-lost.png` | 2304 × 1935 | 项目页：面板，HDR 没有了 |
| `website\page\repair-1.png` 到 `-3` | 1248 × 828 | 项目页：修复的三格 |
| `website\page\levels.png` | 2560 × 962 | 项目页：两块屏各自的亮度 |
| `website\page\screenshot.png` | 2560 × 1082 | 项目页：HDR 截图 |
| `website\page\entry.txt` | 文字 | 项目页的中英文字，已经写成网站代码的样子；也写了每个文件放到网站哪里 |
| `icons\app.ico`、`app.svg`、`app-16.png` 到 `app-256.png` | 16 到 256，共 15 个 | 程序的图标，网站上也能用 |
| `icons\setup.ico`、`setup.svg`、`setup-*.png` | 同上 | 安装包的图标 |
| `github\readme-light.svg`、`readme-dark.svg` | 1280 × 520 | README 顶上的横图，浅色和深色 |
| `github\social-preview.png` | 1280 × 640 | 仓库的预览图，在仓库设置里上传 |

封面上作品名的位置（网站的 `pictureName`）已经量好，写在 `entry.txt` 里。`mediaBackground` 用 `#f8f7f5`。

## 图是怎么来的

面板是真程序的截图（300%，中英各两张，在 `source\panels\`），其他图都是画出来的。显示器和笔记本是自己画的示意，没有用 Apple 的图。

## 版权

© 2026 Red15。海报、广告、视频，和由它们来的网站、GitHub 用图，保留所有权利，不在 MIT 许可里：可以看，不能拿去改、转发或者卖。图标照仓库的 MIT 许可，因为程序要用；画图的脚本也是。字体是 SIL Open Font License，见下面。

© 2026 Red15. The poster, the ads, the videos, and the website and GitHub pictures made from them are not under the MIT License; all rights are reserved. The icons and the scripts are under it.

## 尺寸从哪里来

- **有官方说明**：[Instagram](https://www.facebook.com/business/ads-guide/update/image/instagram-feed) 的 4:5 和 9:16，以及 9:16 里上 14%、下 35%、左右 6% 不放字；[公众号](https://developers.weixin.qq.com/doc/subscription/api/draftbox/draftmanage/api_draft_add.html)封面裁成 2.35:1 和 1:1。
- **没找到官方数字**：小红书的 3:4、朋友圈的投放尺寸、视频号。发之前先传一张草稿看看有没有被裁。

## 改了以后重新导出

只画图，不联网，不碰显示器，也不运行工具本身。在仓库的文件夹里运行，全部导一遍约一分半钟：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File design\portfolio\source\export.ps1
```

只导一部分，用文件名里的字挑，例如只要广告的静图：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File design\portfolio\source\export.ps1 -Only ads -NoFilms
```

预览页在 Git Bash 里重新打包：在 `source` 文件夹里运行 `perl bundle.pl page.html ../index.html`。

- 文字都在 `source\words.js`，图在 `kit.js`（海报和公用零件）、`flats.js`（广告、封面、横图）、`page.js`（项目页）、`icons.js`，动作在 `motion.js`，导出清单是 `set.js`。
- 想换回长名字：把 `source\long-name\` 里的文件盖回 `source\`，再全部导一遍。
- 名字下面那一行网址拉满整行；HDR 的大小由右边线自动算出，不用手调。
- `directions\` 是最早的三个方向，预览页最下面也能打开。那是草稿，上面的话后来改过。
- `source\check\` 用来把视频抽帧，和同一时刻的原画比。

## 字体

西文是 EB Garamond 和 Courier Prime，都是开放许可（`source\fonts\OFL.txt`）。英文大字、名字和标题用 SemiBold，和中文的粗细配齐；小字用常规体。两种粗细是同一个开源项目的同一个版本。中文是 Windows 11 自带的思源宋体。导出的图不需要装任何字体；预览页在没有思源宋体的电脑上，中文会换成别的宋体。

## 查过什么，没查什么

查过：每张图按实际大小看过，没有错字和切掉的字；PDF 用 Windows 自带的引擎打开，和原图一致；六个视频都是 11 秒，抽帧和原画一致；封面、点阵、窄条和整个项目页在网站上查过，从 320 到 2560 像素宽；预览页单独拿出来双击也能开，能点的都点过。

没查：没有真的上传到任何平台，没有打样印刷，视频只在 Edge 里放过。
