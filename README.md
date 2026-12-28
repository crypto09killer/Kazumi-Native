<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Brand/AppIconDark.png">
    <img src="Documentation/Brand/AppIcon.png" width="110" height="110" alt="Kazumi 暖霞琥珀应用图标">
  </picture>
</p>

<h1 align="center">Kazumi Native</h1>

<p align="center">
  <strong>为 iPhone、iPad、Mac、Windows、Android 和 HarmonyOS 打造的原生动漫播放器</strong><br>
  独立维护的非官方客户端 · <a href="#apple-原生客户端">预览 Apple 原生界面并参与维护</a>
</p>

<p align="center">
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.4/Kazumi-0.2.4-build8-Unsigned.ipa"><img src="Documentation/Brand/DownloadMobile.svg" width="210" alt="下载 iOS / iPadOS 0.2.4 未签名 IPA"></a>
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4.dmg"><img src="Documentation/Brand/DownloadMac.svg" width="210" alt="下载 macOS 0.2.4 DMG"></a>
  <br>
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.msi"><img src="Documentation/Brand/DownloadWindows.svg" width="210" alt="下载 Windows 1.0.5 x64 安装包 MSI"></a>
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/android-v0.5.5/Kazumi-Android-0.5.5.apk"><img src="Documentation/Brand/DownloadAndroid.svg" width="210" alt="下载 Android 0.5.5 正式版 APK"></a>
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/harmonyos-v0.1.4/Kazumi-HarmonyOS-0.1.4-release-unsigned.hap"><img src="Documentation/Brand/DownloadHarmonyOS.svg" width="210" alt="下载 HarmonyOS 0.1.4 未签名预览版 HAP"></a>
  <br>
  <sub>
    <a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.4">iOS / iPadOS 0.2.4</a> · 需重签　　<a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.3">macOS 0.2.4</a> · 临时签名，未公证<br>
    <a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/windows-v1.0.5">Windows 1.0.5</a> · x64 未签名预发行版　　<a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/android-v0.5.5">Android 0.5.5</a> · 正式版，需 Android 14+<br>
    <a href="https://github.com/styxyyc/Kazumi-Native/releases/tag/harmonyos-v0.1.4">HarmonyOS 0.1.4</a> · 未签名预览版，手机和平板共用
  </sub>
</p>

<p align="center">
  <a href="Documentation/Brand/FiveDevices.svg"><img src="Documentation/Brand/FiveDevices.svg" width="100%" alt="Android 展示首页，iPhone 与 iPad 分别以单列和双列显示葬送的芙莉莲，后方为 Mac 首页与 Windows 媒体库"></a>
  <br>
  <sub><a href="Documentation/Screenshots/Phone-Detail.jpg">iPhone</a> · <a href="Documentation/Screenshots/Mac-Home.jpg">Mac</a> · <a href="Documentation/Screenshots/Pad-Detail.jpg">iPad</a> · <a href="Documentation/Screenshots/Windows-Library.jpg">Windows</a> · <a href="Documentation/Screenshots/Android-Home.jpg">Android</a> · <a href="Documentation/Brand/AppleDevices.svg">Apple 三设备原图</a></sub>
</p>

<p align="center">
  <a href="使用说明.md"><strong>使用说明</strong></a> · <a href="Documentation/Review.md#应用界面">看原图</a> · <a href="CHANGELOG.md">更新记录</a> · <a href="NOTICE.md">项目声明</a>
</p>

## Apple 原生客户端

Kazumi Native 是参考 [Kazumi](https://github.com/Predidit/Kazumi) 独立开发和维护的非官方客户端。这里招募 **iOS、iPadOS 和 macOS** 的测试者与开发者。版本发布、功能取舍和问题跟进均由本仓库负责。

| 界面预览 | 原生交互 | 验证情况 |
| --- | --- | --- |
| [iPhone](Documentation/Screenshots/Phone-Detail.jpg) | SwiftUI 单列选集，竖屏浏览每集简介 | 维护者已在 iPhone 真机试用，未反馈明显问题 |
| [iPad](Documentation/Screenshots/Pad-Detail.jpg) | 横屏可收起侧栏，并排浏览两列剧集 | 维护者已在 iPad 真机试用，未反馈明显问题 |
| [Mac](Documentation/Screenshots/Mac-Detail.jpg) | SwiftUI 与 AppKit 配合，支持访达导入、系统菜单和快捷键 | [构建 7 的 110 项核心测试通过](https://github.com/styxyyc/Kazumi-Native/blob/macos/TEST_REPORT.md)，欢迎补充窗口和播放实测 |

移动端试用未记录具体构建号。iOS / iPadOS 0.2.4（构建 8）提供未签名 IPA，Mac 0.2.4（构建 7）的 DMG 暂挂在 v0.2.3 发布页，采用临时签名，未经 Apple 公证。

**参与维护**　欢迎帮忙复现选集或续播问题、改进不同窗口尺寸下的布局、补充规则兼容测试。请在[本仓库反馈](https://github.com/styxyyc/Kazumi-Native/issues)，附设备、系统、构建号、复现步骤和预期表现，截图请隐去账号和媒体地址。提交代码时，iOS / iPadOS 请选 `main`，macOS 请选 [`macos`](https://github.com/styxyyc/Kazumi-Native/tree/macos)。

[移动端声明](NOTICE.md) · [移动端第三方归属](THIRD_PARTY_LICENSES.md) · [Mac 声明](https://github.com/styxyyc/Kazumi-Native/blob/macos/NOTICE.md) · [Mac 第三方归属](https://github.com/styxyyc/Kazumi-Native/blob/macos/THIRD_PARTY_LICENSES.md)

## 发现喜欢的番剧

在 [iPhone 首页](Documentation/Screenshots/Phone-Home.jpg)浏览今日放送，或从 [iPad 顶部导航](Documentation/Screenshots/Pad-HomeLandscape.jpg)打开时间表。点海报看简介和评分，选「追番」把作品留在媒体库。想换一批推荐，点[交叉箭头](使用说明.md#首页轮换)，收藏和观看顺序保持不变。

在 Windows 上，按自己的习惯调整首页片架的顺序，或从时间表查看本周放送。在 [Android 首页](Documentation/Screenshots/Android-Home.jpg)查看今日放送，或[搜索片名](Documentation/Screenshots/Android-Search.jpg)打开详情，点爱心收藏。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Screenshots/Windows-Home.jpg">
  <img src="Documentation/Screenshots/Windows-Light.jpg" alt="Windows 首页的精选作品与今日放送">
</picture>

## 从作品详情到选集

手机上单列翻看每集简介，iPad 横屏收起侧栏后并排显示两列。Mac 上也可以收起侧栏，把整个窗口留给作品和剧集。打开 [Windows 详情页](Documentation/Screenshots/Windows-Detail.jpg)，在分集列表里切换海报和列表视图。

[![Mac 上的葬送的芙莉莲，播放、追番和双列分集](Documentation/Screenshots/Mac-Detail.jpg)](Documentation/Screenshots/Mac-Detail.jpg)

## 整理你的媒体库

在 [Windows 媒体库](Documentation/Screenshots/Windows-Library.jpg)按状态找番，或用片单整理收藏。拖入单季文件夹，核对集号与同名字幕后入库。Android 支持多选文件，确认分集对应关系后保存。

在 Mac 上按观看状态筛选海报，或从侧栏直达收藏。打开自己的视频用 **⌘O**，导入整季用 **⇧⌘O**。在 iPhone 和 iPad 上选 **＋ → 导入文件夹**，核对集号后导入播放。[同名字幕随集切换](使用说明.md#从文件导入)，遇到缺集时自动连播会停下。

[![Mac 媒体库中的公开番剧和观看状态筛选](Documentation/Screenshots/Mac-Library.jpg)](Documentation/Screenshots/Mac-Library.jpg)

## 在窗口和全屏之间切换

Windows 上按 **F** 切换全屏，按**空格**暂停，按 **P** 进入迷你置顶窗口。从字幕菜单切换音轨或载入外挂字幕。关窗后，从首页「继续观看」回到上次的位置。

Mac 独立播放窗口可切换全屏。拖动进度条定位，直接调节音量、倍速和画幅。视频带有多条音轨或字幕时，可在播放中切换。

[![Windows 窗口播放 Big Buck Bunny](Documentation/Screenshots/Windows-Playback.jpg)](Documentation/Screenshots/Windows-Playback.jpg)

<p align="center"><sub><a href="Documentation/Screenshots/Windows-Fullscreen.jpg">Windows 全屏</a> · <a href="Documentation/Screenshots/Mac-Playback.jpg">Mac 窗口</a> · <a href="Documentation/Screenshots/Mac-Fullscreen.jpg">Mac 全屏</a> · <a href="Documentation/Screenshots/Phone-Playback.jpg">iPhone 横屏</a> · <a href="Documentation/Screenshots/Pad-Playback.jpg">iPad 横屏</a><br>
<a href="https://peach.blender.org/about/">Big Buck Bunny</a> © 2008 Blender Foundation · <a href="https://creativecommons.org/licenses/by/3.0/">CC BY 3.0</a> · <a href="THIRD_PARTY_LICENSES.md">无声节选来源</a></sub></p>

**继续观看**　手机和平板双击画面两侧可跳转 10 秒，长按临时加速。下滑退出后，从首页「继续观看」回到上次的位置。

**iPhone 与 iPad 浏览**　点首页的「排行榜」切换日、周、月、年和总榜。在首页向下滑可按首播日期浏览最新动画。点「热门动画」或「高分佳作」的标题可连续翻页，返回时保留阅读位置。[榜单口径和刷新方式](使用说明.md#首页与排行榜)

**iPhone 与 iPad 自动选源**　播放器按实际出画速度、下载带宽和播放倍速选择线路。播放期间可提前准备一条同集备用线路，持续卡顿时从停顿处接着看。预备会增加流量，默认仅在非计费网络开启。可在 **设置 → 视频源规则 → 提前准备备用源** 调整。Bangumi 提供目录和海报，播放需自备视频或[有权访问的来源](使用说明.md#获取视频源规则)。

[播放手势与键盘](使用说明.md#播放操作) · [跳过片头片尾](使用说明.md#续播和片头片尾) · [离线观看](使用说明.md#离线观看) · [清理缓存](使用说明.md#清理海报和缩略图)

## 安装到设备

### iPhone 与 iPad · iOS / iPadOS 27+

1. [下载未签名 IPA](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.4/Kazumi-0.2.4-build8-Unsigned.ipa)。iPhone 和 iPad 共用一个文件，图标已经包含在内。
2. 将 IPA 导入你信任的侧载工具，用自己的有效签名重签并安装。详细步骤见[安装说明](使用说明.md#安装到设备)。
3. 打开 Kazumi，点 **＋ → 从“文件”选取** 播放自己的视频。手边没有视频时，选 **播放测试片** 即可试播。

若直链打不开，到 [移动版发布页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.4)，展开 **Assets**，选 `Kazumi-0.2.4-build8-Unsigned.ipa`。本版已通过模拟器回归，真机重签安装仍待验证。

[iPhone 与 iPad 版 0.2.4 · 构建 8](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.4) · 29.50 MiB · [SHA-256](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.4/Kazumi-0.2.4-build8-Unsigned.ipa.sha256)

### Mac · macOS 26+

**macOS 0.2.4 · 构建 7**　[下载 DMG](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4.dmg) · [应用 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4.zip) · [SHA-256](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4-SHA256SUMS.txt) · [使用说明](https://github.com/styxyyc/Kazumi-Native/blob/macos-v0.2.4/使用说明.md)

打开 DMG，将 Kazumi 拖入「应用程序」。升级时请先退出旧版。Apple 芯片与 Intel 共用安装包，Intel 尚未实机验证。本版使用 ad hoc 临时签名，未经 Apple 公证，系统可能阻止启动。

- 最新动画、热门和高分榜支持连续浏览。可拖动栏目调整首页顺序，按需安装单条规则或一键补齐。
- 在「设置 → 视频源规则」中分别控制卡顿换线和开播前试播。在「设置 → Bangumi」中可选双向追番和普通分集已看同步。iOS / iPadOS 0.2.4 仍使用手动收藏操作。

Mac 0.2.4 的安装包保留在 [v0.2.3 发布页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.3)。页尾自动生成的 Source code 对应移动版。Mac 开发请使用 [Mac 源码与文档 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4-Source.zip) 或 [macos-v0.2.4 标签](https://github.com/styxyyc/Kazumi-Native/tree/macos-v0.2.4)。[开发分支](https://github.com/styxyyc/Kazumi-Native/tree/macos) · [交接说明](https://github.com/styxyyc/Kazumi-Native/blob/macos-v0.2.4/HANDOFF.md)

### Windows · Windows 10 1809 及以上 / Windows 11 x64

[下载 x64 安装包](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.msi) · [MSI 校验值](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.msi.sha256) · [便携 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.zip) · [ZIP 校验值](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.zip.sha256) · [预发行说明](https://github.com/styxyyc/Kazumi-Native/releases/tag/windows-v1.0.5) · [使用指南](Documentation/Windows.md)

双击 MSI 为当前账户安装，首次安装可输入路径或点「浏览」选择空文件夹。升级和修复沿用原目录。换盘时请先卸载再安装，媒体库和设置会保留。使用便携版时，将 ZIP 完整解压到独立的可写文件夹，再运行 `Kazumi.exe`。

两个包均已包含 .NET 和 LibVLC。当前预发行版未签名，请先核对下载来源与校验值。暂无 ARM64 原生包。打开主窗口的 **设置 → 软件更新** 可检查 Windows 预发行版。

点播放后，Windows 会从已启用的来源中自动匹配本集，先解出画面的一路先播。点「切换来源」可查看已试播成功的备选。画面偏糊时，可在「更多 → 画面与画质」查看实际分辨率和放大倍数。[选源和画质说明](Documentation/Windows.md#播放与声音)

首次使用 Windows 版，可从 **设置 → 视频源规则 → 直连规则** 选择 guangsu、mdzy 或 lzizy。三条规则可离线安装，启用后会把公开片名或搜索词发给对应站点。只使用可信且有权访问的来源。详见[选源与网络设置](Documentation/Windows.md#直连规则与网络)。

### Android · Android 14+（API 34）

[下载 0.5.5 APK](https://github.com/styxyyc/Kazumi-Native/releases/download/android-v0.5.5/Kazumi-Android-0.5.5.apk) · [SHA-256](https://github.com/styxyyc/Kazumi-Native/releases/download/android-v0.5.5/SHA256SUMS.txt) · [版本说明](https://github.com/styxyyc/Kazumi-Native/releases/tag/android-v0.5.5) · [源码 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/android-v0.5.5/Kazumi-Android-0.5.5-source.zip) · [源码与构建指南](https://github.com/styxyyc/Kazumi-Native/tree/android)

日常安装请选择 **Kazumi-Android-0.5.5.apk**，核对 SHA-256 后覆盖安装。进入 **首页 → 设置 → 检查更新** 可以升级或选择历史回退。切换到旧版前请先备份重要数据。

如果 0.5.5 无法打开，可选择对应的 [0.5.4 回退包](https://github.com/styxyyc/Kazumi-Native/releases/download/android-v0.5.5/Kazumi-Restore-0.5.4.apk) 或 [0.5.2 回退包](https://github.com/styxyyc/Kazumi-Native/releases/download/android-v0.5.5/Kazumi-Restore-0.5.2.apk) 覆盖安装，无需先卸载。两份回退包仅适用于 0.5.5 版本组。

从首页右上角的齿轮进入[规则仓库](https://github.com/styxyyc/Kazumi-Native/blob/android-v0.5.5/docs/ACCEPTANCE-042.md#规则仓库)，预览并安装可信且有权使用的规则。[更新方式与验证记录](https://github.com/styxyyc/Kazumi-Native/blob/android-v0.5.5/docs/ACCEPTANCE-055.md)

### HarmonyOS 7 · API 26

[下载 0.1.4 未签名 HAP](https://github.com/styxyyc/Kazumi-Native/releases/download/harmonyos-v0.1.4/Kazumi-HarmonyOS-0.1.4-release-unsigned.hap) · [SHA-256](https://github.com/styxyyc/Kazumi-Native/releases/download/harmonyos-v0.1.4/Kazumi-HarmonyOS-0.1.4-release-unsigned.hap.sha256) · [版本说明](https://github.com/styxyyc/Kazumi-Native/releases/tag/harmonyos-v0.1.4) · [源码与构建指南](https://github.com/styxyyc/Kazumi-Native/tree/harmonyos)

手机和平板共用一个未签名 HAP，**安装前需要自行签名**。已完成主机测试和 SDK 界面预览，真机安装与播放仍待验证。

[手机首页](https://github.com/styxyyc/Kazumi-Native/blob/harmonyos/docs/screenshots/Phone-Home-014.jpg)使用底部导航，[平板详情](https://github.com/styxyyc/Kazumi-Native/blob/harmonyos/docs/screenshots/Pad-Detail.jpg)使用双列选集。可从「＋」打开自己的文件或 HTTPS 媒体直链，也可[配置视频源](https://github.com/styxyyc/Kazumi-Native/blob/harmonyos/docs/SOURCES.md)。查看[与 iOS 的差异](https://github.com/styxyyc/Kazumi-Native/blob/harmonyos/docs/IOS.md)及[验收记录](https://github.com/styxyyc/Kazumi-Native/blob/harmonyos/docs/TEST_REPORT.md)。

## 开发

[Windows 源码与构建](https://github.com/styxyyc/Kazumi-Native/tree/windows) · [测试与限制](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/VERIFICATION.md) · [来源与隐私](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/SOURCES.md) · [第三方许可](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/NOTICE.md) · [Android 工程](https://github.com/styxyyc/Kazumi-Native/tree/android)

主分支的 iPhone 与 iPad 版使用 SwiftUI、AVKit 和 AVFoundation 实现。源码构建和测试请看[开发指南](DEVELOPMENT.md)。后续开发可从[工程交接](HANDOFF.md)、[协作说明](AGENTS.md)、[验证记录](TEST_REPORT.md#交付版验证摘要)与[已知问题](KNOWN_ISSUES.md)开始。

## 许可与声明

Kazumi Native 是参考 [Kazumi](https://github.com/Predidit/Kazumi) 独立开发的非官方客户端，与原团队没有隶属关系。原版请访问 [kazumi.app](https://kazumi.app/)。应用不提供番剧正片。截图中的作品、封面和资料归相应权利人所有，请仅使用获授权的内容。

程序采用 [GNU GPL 第 3 版](LICENSE)，独立的 KazumiRules 规则仓库采用 [MIT 许可](Licenses/KazumiRules-MIT.txt)。再分发前请阅读[项目声明](NOTICE.md)与[第三方归属](THIRD_PARTY_LICENSES.md)。反馈问题前请移除个人资料、媒体地址和凭据，详见[隐私与联网说明](Documentation/Privacy.md)。
