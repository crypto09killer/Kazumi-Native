<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Brand/AppIconDark.png">
    <img src="Documentation/Brand/AppIcon.png" width="110" height="110" alt="Kazumi 暖霞琥珀应用图标">
  </picture>
</p>

<h1 align="center">Kazumi Native</h1>

<p align="center">
  <strong>为 iPhone、iPad 和 Mac 设计的原生番剧播放器</strong><br>
  基于 SwiftUI 构建 · 独立维护的非官方客户端
</p>

<p align="center">
  <a href="Documentation/Brand/AppleDevices.svg"><img src="Documentation/Brand/AppleDevices.svg" width="100%" alt="Kazumi Native 在 iPhone、iPad 和 Mac 上的界面"></a>
</p>

<p align="center">
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.4/Kazumi-0.2.4-build8-Unsigned.ipa"><img src="Documentation/Brand/DownloadMobile.svg" width="210" alt="下载 iOS / iPadOS 0.2.4 未签名 IPA"></a>
  <a href="https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4.dmg"><img src="Documentation/Brand/DownloadMac.svg" width="210" alt="下载 macOS 0.2.4 DMG"></a>
</p>

<p align="center">
  <a href="#安装到设备">安装与校验</a> · <a href="使用说明.md">使用说明</a> · <a href="KNOWN_ISSUES.md">已知问题</a> · <a href="CONTRIBUTING.md">参与开发</a>
</p>

## Apple 原生客户端

在时间表里找到今天更新的番剧，点「追番」加入媒体库。也可以导入自己的视频文件夹，核对集号后从上次的进度继续看。

- **[iPhone](Documentation/Screenshots/Phone-Detail.jpg)**　单列浏览分集简介。播放时双击画面两侧快退或快进 10 秒，长按临时加速。
- **[iPad](Documentation/Screenshots/Pad-Detail.jpg)**　横屏收起侧栏，两列并排选集。从[顶部导航](Documentation/Screenshots/Pad-HomeLandscape.jpg)打开时间表。
- **[Mac](Documentation/Screenshots/Mac-Library.jpg)**　按观看状态筛选媒体库。按 ⌘O 打开单个视频，按 ⇧⌘O 导入整季，在独立窗口播放。

[![Mac 上的葬送的芙莉莲，播放、追番和双列分集](Documentation/Screenshots/Mac-Detail.jpg)](Documentation/Screenshots/Mac-Detail.jpg)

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

Mac 0.2.4 的安装包保留在 [v0.2.3 发布页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.3)。页尾自动生成的 Source code 对应移动版。Mac 开发请使用 [Mac 源码与文档 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4-Source.zip) 或 [macos-v0.2.4 标签](https://github.com/styxyyc/Kazumi-Native/tree/macos-v0.2.4)。[开发分支](https://github.com/styxyyc/Kazumi-Native/tree/macos)

## 参与维护

欢迎一起改进分集匹配、播放续接和窗口布局。[贡献指南](CONTRIBUTING.md)列出了两个分支的构建方法和测试入口。反馈问题请使用[本仓库 Issues](https://github.com/styxyyc/Kazumi-Native/issues)。

维护者已在 iPhone 和 iPad 真机试用，未反馈明显问题，未记录具体构建号。各版本的测试环境和覆盖范围见[移动端验证记录](TEST_REPORT.md)和 [Mac 验证记录](https://github.com/styxyyc/Kazumi-Native/blob/macos/TEST_REPORT.md)。

## 许可与声明

Kazumi Native 是参考 [Kazumi](https://github.com/Predidit/Kazumi) 独立开发的非官方客户端，与原团队没有隶属关系。原版请访问 [kazumi.app](https://kazumi.app/)。应用不提供番剧正片。截图中的作品、封面和资料归相应权利人所有，请仅使用获授权的内容。

程序采用 [GNU GPL 第 3 版](LICENSE)，独立的 KazumiRules 规则仓库采用 [MIT 许可](Licenses/KazumiRules-MIT.txt)。再分发前请阅读[项目声明](NOTICE.md)与[第三方归属](THIRD_PARTY_LICENSES.md)。反馈问题前请移除个人资料、媒体地址和凭据，详见[隐私与联网说明](Documentation/Privacy.md)。

[移动端声明](NOTICE.md) · [移动端第三方归属](THIRD_PARTY_LICENSES.md) · [Mac 声明](https://github.com/styxyyc/Kazumi-Native/blob/macos/NOTICE.md) · [Mac 第三方归属](https://github.com/styxyyc/Kazumi-Native/blob/macos/THIRD_PARTY_LICENSES.md)

[其他平台的实验版本](Documentation/OtherPlatforms.md)
