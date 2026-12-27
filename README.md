<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Brand/AppIconDark.png">
    <img src="Documentation/Brand/AppIcon.png" width="110" height="110" alt="Kazumi 暖霞琥珀应用图标">
  </picture>
</p>

<h1 align="center">Kazumi Native</h1>

<p align="center">
  <strong>iPhone、iPad 和 Mac 原生动漫播放器</strong><br>
  发现新番，整季导入，接着上次的进度看。
</p>

<p align="center">
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-0.2.2-Unsigned.ipa"><img src="Documentation/Brand/DownloadMobile.svg" width="210" alt="下载 iOS / iPadOS 未签名 IPA"></a>
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-macOS-0.2.2.dmg"><img src="Documentation/Brand/DownloadMac.svg" width="210" alt="下载 macOS 客户端 DMG"></a>
  <br>
  <sub>移动版 0.2.2 · 需重签　　Mac 版 0.2.2 · 临时签名，未公证</sub>
</p>

<p align="center">
  <a href="Documentation/Brand/AppleDevices.svg"><img src="Documentation/Brand/AppleDevices.svg" width="100%" alt="iPhone 与 iPad 分别以单列和双列显示葬送的芙莉莲，后方为 Mac 首页"></a>
  <br>
  <sub><a href="Documentation/Screenshots/Phone-Detail.jpg">iPhone</a> · <a href="Documentation/Screenshots/Mac-Home.jpg">Mac</a> · <a href="Documentation/Screenshots/Pad-Detail.jpg">iPad</a></sub>
</p>

<p align="center">
  <a href="使用说明.md"><strong>使用说明</strong></a> · <a href="Documentation/Review.md#应用界面">看原图</a> · <a href="CHANGELOG.md">更新记录</a> · <a href="NOTICE.md">项目声明</a>
</p>

## 发现喜欢的番剧

在 [iPhone 首页](Documentation/Screenshots/Phone-Home.jpg)浏览今日放送，或从 [iPad 顶部导航](Documentation/Screenshots/Pad-HomeLandscape.jpg)打开时间表。点海报看简介和评分，选「追番」把作品留在媒体库。想换一批推荐，点[交叉箭头](使用说明.md#首页轮换)，收藏和观看顺序保持不变。

## 一部作品，三种选集布局

手机上单列翻看每集简介，iPad 横屏收起侧栏后并排显示两列。Mac 上也可以收起侧栏，把整个窗口留给作品和剧集。

[![Mac 上的葬送的芙莉莲，播放、追番和双列分集](Documentation/Screenshots/Mac-Detail.jpg)](Documentation/Screenshots/Mac-Detail.jpg)

## 整理你的媒体库

在 Mac 上按观看状态筛选海报，或从侧栏直达收藏。打开自己的视频用 **⌘O**，导入整季用 **⇧⌘O**。在 iPhone 和 iPad 上选 **＋ → 导入文件夹**，核对集号后导入播放。[同名字幕随集切换](使用说明.md#从文件导入)，遇到缺集时自动连播会停下。

[![Mac 媒体库中的公开番剧和观看状态筛选](Documentation/Screenshots/Mac-Library.jpg)](Documentation/Screenshots/Mac-Library.jpg)

## 在窗口和全屏之间切换

Mac 独立播放窗口可切换全屏。拖动进度条定位，直接调节音量、倍速和画幅。视频带有多条音轨或字幕时，可在播放中切换。

[![Mac 窗口播放 Big Buck Bunny，底部显示玻璃控制条](Documentation/Screenshots/Mac-Playback.jpg)](Documentation/Screenshots/Mac-Playback.jpg)

<p align="center"><sub><a href="Documentation/Screenshots/Mac-Fullscreen.jpg">Mac 全屏</a> · <a href="Documentation/Screenshots/Phone-Playback.jpg">iPhone 横屏</a> · <a href="Documentation/Screenshots/Pad-Playback.jpg">iPad 横屏</a><br>
<a href="https://peach.blender.org/about/">Big Buck Bunny</a> © 2008 Blender Foundation · <a href="https://creativecommons.org/licenses/by/3.0/">CC BY 3.0</a> · <a href="THIRD_PARTY_LICENSES.md">无声节选来源</a></sub></p>

**继续观看**　手机和平板双击画面两侧可跳转 10 秒，长按临时加速。下滑退出后，从首页「继续观看」回到上次的位置。

**移动版 0.2.2**　按首帧耗时和实测带宽自动选源，持续卡顿时尝试从当前进度换线。试播会增加流量，可在 **设置 → 视频源规则** 关闭自动匹配。Bangumi 提供目录和海报，播放需自备视频或[有权访问的来源](使用说明.md#获取视频源规则)。

[播放手势与键盘](使用说明.md#播放操作) · [跳过片头片尾](使用说明.md#续播和片头片尾) · [离线观看](使用说明.md#离线观看) · [清理缓存](使用说明.md#清理海报和缩略图)

## 安装到设备

### iPhone 与 iPad · iOS / iPadOS 27+

1. [下载未签名 IPA](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-0.2.2-Unsigned.ipa)。iPhone 和 iPad 共用一个文件，图标已经包含在内。
2. 将 IPA 导入你信任的侧载工具，用自己的有效签名重签并安装。详细步骤见[安装说明](使用说明.md#安装到设备)。
3. 打开 Kazumi，点 **＋ → 从“文件”选取** 播放自己的视频。手边没有视频时，选 **播放测试片** 即可试播。

若直链打不开，到[统一发布页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.2)展开 **Assets**，选 `Kazumi-0.2.2-Unsigned.ipa`。本版已通过模拟器回归，真机重签安装仍待验证。

[iPhone 与 iPad 版 0.2.2](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.2) · 29.02 MiB · [SHA-256](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-0.2.2-Unsigned.ipa.sha256)

### Mac · macOS 26+

Mac 版 0.2.2 支持鼠标按页浏览、触控板横滑和关窗续播。在**设置 → 视频源规则**中可开启试播比较和卡顿换源，默认关闭。

[下载 DMG](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-macOS-0.2.2.dmg)，打开后将 Kazumi 拖入「应用程序」。0.2.2 为临时签名，尚未完成 Apple 公证，系统可能阻止启动。Apple 芯片与 Intel 共用安装包，Intel 尚未实机验证。

[统一发布页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.2) · [应用 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-macOS-0.2.2.zip) · [Mac SHA-256](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-macOS-0.2.2-SHA256SUMS.txt) · [Mac 源码 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.2/Kazumi-macOS-0.2.2-Source.zip) · [Mac 使用说明](https://github.com/styxyyc/Kazumi-Native/blob/macos/使用说明.md) · [Mac 源码](https://github.com/styxyyc/Kazumi-Native/tree/macos) · [开发交接](https://github.com/styxyyc/Kazumi-Native/blob/macos/HANDOFF.md)

GitHub 自动生成的 Source code 对应移动版。Mac 请选择上方的 Mac 源码 ZIP 或检出 `macos-v0.2.2` 标签。

## 开发

使用 SwiftUI、AVKit 和 AVFoundation 实现。源码构建和测试请看[开发指南](DEVELOPMENT.md)。后续开发可从[工程交接](HANDOFF.md)、[协作说明](AGENTS.md)、[验证记录](TEST_REPORT.md#交付版验证摘要)与[已知问题](KNOWN_ISSUES.md)开始。

## 许可与声明

Kazumi Native 是参考 [Kazumi](https://github.com/Predidit/Kazumi) 独立开发的非官方客户端，与原团队没有隶属关系。原版请访问 [kazumi.app](https://kazumi.app/)。应用不提供番剧正片。截图中的作品、封面和资料归相应权利人所有，请仅使用获授权的内容。

程序采用 [GNU GPL 第 3 版](LICENSE)，独立的 KazumiRules 规则仓库采用 [MIT 许可](Licenses/KazumiRules-MIT.txt)。再分发前请阅读[项目声明](NOTICE.md)与[第三方归属](THIRD_PARTY_LICENSES.md)。反馈问题前请移除个人资料、媒体地址和凭据，详见[隐私与联网说明](Documentation/Privacy.md)。
