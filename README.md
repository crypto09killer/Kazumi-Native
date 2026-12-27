<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Brand/AppIconDark.png">
    <img src="Documentation/Brand/AppIcon.png" width="110" height="110" alt="Kazumi 暖霞琥珀应用图标">
  </picture>
</p>

<h1 align="center">Kazumi Native</h1>

<p align="center">
  <strong>为 iPhone 和 iPad 打造的原生动漫播放器</strong><br>
  整季导入，字幕随集切换。下次打开，接着上次的进度看。
</p>

<p align="center">
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-0.2.2-Unsigned.ipa"><img src="Documentation/Brand/Download.svg" width="207" alt="下载未签名 IPA"></a>
</p>
<p align="center">
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.2">v0.2.2</a> · 29.02 MiB · iOS / iPadOS 27+ · <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-0.2.2-Unsigned.ipa.sha256">SHA-256</a> · <a href="使用说明.md#安装到设备">重签与侧载</a>
</p>

<p align="center">
  <strong>Mac 原生版 · macOS 26+</strong>　<a href="https://github.com/styxyyc/Kazumi-Native/releases/download/macos-v0.2.1/Kazumi-macOS-0.2.1.dmg">下载 DMG</a>　·　<a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/macos-v0.2.1">ZIP 和校验</a>　·　<a href="https://github.com/styxyyc/Kazumi-Native/tree/macos">Mac 源码</a>　·　<a href="https://github.com/styxyyc/Kazumi-Native/blob/macos/使用说明.md">使用说明</a>　·　<a href="https://github.com/styxyyc/Kazumi-Native/blob/macos/HANDOFF.md">开发交接</a>
</p>

<p align="center">
  <a href="Documentation/Review.md#应用界面"><img src="Documentation/Brand/Devices.svg" width="100%" alt="《葬送的芙莉莲》详情页，左侧为 iPad Air 横屏顶部导航和全宽双列剧集，右侧为 iPhone 17 Pro Max 竖屏选集"></a>
  <br>
  <sub><a href="Documentation/Screenshots/Pad-Detail.jpg">iPad Air 11 英寸 (M4)</a>　·　<a href="Documentation/Screenshots/Phone-Detail.jpg">iPhone 17 Pro Max</a>　·　27.3 模拟器截图</sub>
</p>

<p align="center">
  <a href="使用说明.md"><strong>使用说明</strong></a>　·　<a href="Documentation/Review.md#应用界面">双端界面</a>　·　<a href="CHANGELOG.md">更新记录</a>　·　<a href="NOTICE.md">项目声明</a>
</p>

## 安装到设备

1. [下载未签名 IPA](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-0.2.2-Unsigned.ipa)。iPhone 和 iPad 共用一个文件，图标已经包含在内。
2. 将 IPA 导入你信任的侧载工具，用自己的有效签名重签并安装。详细步骤见[安装说明](使用说明.md#安装到设备)。
3. 打开 Kazumi，点 **＋ → 从“文件”选取** 播放自己的视频。手边没有视频时，选 **播放测试片** 即可试播。

若直链打不开，到[版本页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.2)展开 **Assets**，选 `Kazumi-0.2.2-Unsigned.ipa`。本版已通过模拟器回归，真机重签安装仍待验证。

## 从找番到续播

**找一部想看的番。** 在 [iPhone 首页](Documentation/Screenshots/Phone-Home.jpg)浏览今日放送，或用 [iPad 顶部导航](Documentation/Screenshots/Pad-HomeLandscape.jpg)切换时间表和媒体库。点海报进入详情，选「追番」加入收藏。Bangumi 提供条目和海报，播放需自备视频或[有权访问的来源](使用说明.md#获取视频源规则)。

**换一批推荐。** 顶部精选每 8 秒翻页，可以暂停。点交叉箭头同时更换精选与公开列表的预览，继续观看和收藏保持原顺序。[首页轮换规则](使用说明.md#首页轮换)

**点播放就能接着看。** 0.2.2 按视频首帧耗时和实测带宽自动选源，持续卡顿时尝试从当前进度换线。试播会增加流量，可在 **设置 → 视频源规则** 关闭自动匹配。[选源与隐私](Documentation/Privacy.md)

**一次导入整季。** 选 **＋ → 导入文件夹**，核对集号后点 **导入并播放**。同名字幕可随集切换。遇到缺集时，自动连播会停下。[导入与字幕配对](使用说明.md#从文件导入)

<p align="center">
  <a href="Documentation/Screenshots/Phone-Playback.jpg"><img src="Documentation/Brand/Player.svg" width="90%" alt="iPhone 横屏播放 Big Buck Bunny，显示原生进度条、字幕和快进快退控件"></a>
  <br>
  <sub><a href="Documentation/Screenshots/Phone-Playback.jpg">iPhone 横屏</a>　·　<a href="Documentation/Screenshots/Pad-Playback.jpg">iPad 横屏</a>　·　<a href="https://peach.blender.org/about/">Big Buck Bunny</a> © 2008 Blender Foundation · <a href="https://creativecommons.org/licenses/by/3.0/">CC BY 3.0</a></sub>
</p>

**随时接着看。** 双击两侧快退或快进 10 秒，长按临时加速，松手恢复。下滑退出，下次从首页「继续观看」回到原处。

[播放手势与键盘](使用说明.md#播放操作) · [跳过片头片尾](使用说明.md#续播和片头片尾) · [离线观看](使用说明.md#离线观看) · [清理缓存](使用说明.md#清理海报和缩略图)

## 开发

使用 SwiftUI、AVKit 和 AVFoundation 实现。源码构建和测试请看[开发指南](DEVELOPMENT.md)。后续开发可从[工程交接](HANDOFF.md)、[协作说明](AGENTS.md)、[验证记录](TEST_REPORT.md#交付版验证摘要)与[已知问题](KNOWN_ISSUES.md)开始。

## 许可与声明

Kazumi Native 是参考 [Kazumi](https://github.com/Predidit/Kazumi) 独立开发的非官方客户端，与原团队没有隶属关系。原版请访问 [kazumi.app](https://kazumi.app/)。应用不提供番剧正片。截图中的作品、封面和资料归相应权利人所有，请仅使用获授权的内容。

程序采用 [GNU GPL 第 3 版](LICENSE)，独立的 KazumiRules 规则仓库采用 [MIT 许可](Licenses/KazumiRules-MIT.txt)。再分发前请阅读[项目声明](NOTICE.md)与[第三方归属](THIRD_PARTY_LICENSES.md)。反馈问题前请移除个人资料、媒体地址和凭据，详见[隐私与联网说明](Documentation/Privacy.md)。
