<h1 align="center">Kazumi Native</h1>
<p align="center"><strong>在 iPhone 和 iPad 上整理番剧、选集、接着看。</strong></p>
<p align="center">0.1.0 · iOS / iPadOS 27+ · SwiftUI · AVPlayer · GPLv3</p>

<p align="center">
  <a href="使用说明.md">图文使用说明</a> ·
  <a href="Documentation/Review.md">双端界面</a> ·
  <a href="#开发">从源码运行</a> ·
  <a href="HANDOFF.md">开发交接</a> ·
  <a href="NOTICE.md">项目声明</a>
</p>

**非官方原生客户端。** 本项目参考 [Kazumi](https://github.com/Predidit/Kazumi)，由独立贡献者使用 Swift 实现，与官方团队没有隶属关系。Bangumi 提供条目资料。应用不提供番剧正片，可直接使用自己的文件或有权访问的媒体来源。原版请访问 [kazumi.app](https://kazumi.app/)。

| 首页 · 浏览今天的放送 | 详情 · 追番与选集 |
| :---: | :---: |
| <a href="Documentation/Screenshots/Phone-Home.jpg"><img src="Documentation/Screenshots/Phone-Home.jpg" width="255" alt="iPhone 首页的精选与今日放送"></a> | <a href="Documentation/Screenshots/Phone-Detail.jpg"><img src="Documentation/Screenshots/Phone-Detail.jpg" width="255" alt="作品详情与分集入口"></a> |

## 第一次打开

1. **先看一段**。点首页右上角 **＋ → 播放测试片**。内置《归鸟》只有 40 秒，画面无声，也不会写入历史。试播无需账号、视频源规则或外部服务。
2. **再导入一季**。点 **＋ → 导入文件夹**，核对集号和字幕，点 **导入并播放**。已有集号可选择保留，遇到缺集会停下来。用[两集原创样片](Documentation/Demo.md)可以完整体验这条流程。
3. **下次从首页继续**。下滑退出，从 **继续观看** 返回上次的位置。长按某一集可从头播放。需要[换源](使用说明.md#获取视频源规则)、[下载](使用说明.md#离线观看)或[清理缓存](使用说明.md#清理海报和缩略图)时，可按使用说明操作。

### iPad 横屏与窄窗口

横屏时，侧栏可以直接进入媒体库、观看历史和本地媒体。缩窄窗口后，导航随可用宽度调整。[打开 iPad 竖屏详情](Documentation/Screenshots/Pad-Detail.jpg) 可查看完整的作品介绍和选集布局。

| iPad Air 11 英寸 (M4) · 横屏首页 | iPad · 轻点画面唤出控制条 |
| :---: | :---: |
| [![横屏首页侧栏和精选](Documentation/Screenshots/Pad-HomeLandscape.jpg)](Documentation/Screenshots/Pad-HomeLandscape.jpg) | [![iPad 横屏播放自制样片](Documentation/Screenshots/Pad-RotateLandscape.jpg)](Documentation/Screenshots/Pad-RotateLandscape.jpg) |

## 播放操作

[![iPhone 17 Pro Max 横屏播放。双击两侧跳转，长按临时加速，向下滑动退出](Documentation/Screenshots/Phone-RotateLandscape.jpg)](Documentation/Screenshots/Phone-RotateLandscape.jpg)

| 想做什么 | 直接操作 |
| --- | --- |
| 暂停、快进或快退 | 双击中央切换播放，双击两侧默认跳转 10 秒。 |
| 快速定位 | 左右滑动或拖进度条。本地文件可预览画面。长按临时加速，松手恢复。 |
| 选集、切换字幕 | 轻点画面，在底栏打开选集或音轨与字幕。片单达到 8 集时可搜索。 |
| 切换画幅或横屏 | 双指张开填满，捏合恢复。iPhone 点右下角旋转，iPad 跟随窗口。 |
| 睡前观看 | 右上角 **··· → 定时暂停**，可选本集结束时。 |

[完整手势与键盘操作](使用说明.md#播放操作) · [自动连播与片头片尾](使用说明.md#续播和片头片尾) · [字幕与弹幕](使用说明.md#字幕与弹幕) · [投屏](使用说明.md#在电视上观看)

## 直接预览

- 在 GitHub 打开[界面实拍](Documentation/Review.md)，点图看大图。克隆到本机后可用浏览器打开 [Documentation/Preview.html](Documentation/Preview.html)，对照首页、详情、横屏播放三个场景，方向键翻页，点击图片可放大。保留同目录的 `Screenshots` 文件夹。
- 这份仓库交付源码、测试、开发文档和内置测试片。IPA、模拟器应用包、录屏、额外演示包和私有配置均单独保存在本地。内置试播可直接使用。第二集可按[演示说明](Documentation/Demo.md#在-mac-上重新生成)生成。

## 开发

使用装有 iOS 27 SDK 的 Mac。验证环境为 Xcode 27.3。克隆后，**先从仓库根目录生成应用图标**。脚本使用本机 Xcode 的 Icon Composer 和项目中的矢量设计生成分层蒙版及设置页缩略图。首次生成后即可正常开发。

~~~sh
python3 Scripts/PrepareAssets.py
~~~

然后打开 [Kazumi.xcodeproj](Kazumi.xcodeproj)，选择共享方案 **Kazumi** 和 iOS 27+ 模拟器，按 **⌘R** 运行。核心逻辑位于本地 Swift 包 [KazumiCore](Core/Package.swift)，无需配置服务密钥。真机安装需单独签名，步骤见[设备验收](Documentation/DeviceValidation.md)。

在仓库根目录执行离线测试和无签名设备构建。

```sh
xcrun swift test --package-path Core --scratch-path .builds/core --jobs 2
xcodebuild -project Kazumi.xcodeproj -scheme Kazumi -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .builds/Device -jobs 2 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO AD_HOC_CODE_SIGNING_ALLOWED=NO build
```

### 运行含真实系统播放器的测试

先在工程根目录准备用于验证 HLS、下载和同步的本机回环服务。保持终端运行，在 Xcode 选一台模拟器执行 **Product → Test**。本轮常规字号回归的具体筛选参数见[测试命令](TEST_REPORT.md#使用常规字号复测)。

```sh
xcrun swift Scripts/SegmentFixture.swift Kazumi/Resources/Dusk.mp4 .builds/hls
xcrun swift Scripts/AlternateTracks.swift .builds/hls
python3 Scripts/OfflineFixture.py 5400
```

测试端口为 18374、18376 和 18377。Syncplay 用例利用系统 openssl 在本机生成临时证书。服务 90 分钟后关闭，可用 Control-C 提前结束。缺少必要服务时部分用例会跳过。公开目录的界面测试需要网络。

<details>
<summary>可选的联网测试、外部规则样本和代码检查</summary>

仅在需要复测公开接口时启用第一条命令。第二条需要先在本地准备 [KazumiRules](https://github.com/Predidit/KazumiRules) 目录。

```sh
KAZUMI_NETWORK_TESTS=1 xcrun swift test --package-path Core --scratch-path .builds/core
KAZUMI_RULES_DIR="$PWD/.reference/KazumiRules" xcrun swift test --package-path Core --scratch-path .builds/core
xcrun swift-format lint --strict --recursive Kazumi Core/Sources/KazumiCore Core/Tests KazumiTests KazumiUITests Scripts
python3 Scripts/CheckDocumentation.py
```

</details>

### 已验证的范围

| 环境 | 结果 |
| --- | --- |
| iPhone 17 Pro Max · 27.3 模拟器 | 常规字号 135 项通过，跳过 5 项 iPad 专用操作 |
| iPad Air 11 英寸 (M4) · 27.3 模拟器 | 常规字号 140 项通过，包括窗口变化、侧栏和键盘 |
| 脱敏工程 | 70 项离线核心测试通过，4 项按条件跳过。通用 iOS arm64 Release 未签名构建通过 |

双端数字来自 [0.1.0 回归记录](TEST_REPORT.md#交付版验证摘要)。真机上的画中画、锁屏、后台、发热耗电，以及外部服务和实际接收设备仍需[逐项验证](KNOWN_ISSUES.md)。当前快照含移动版源码和 [macOS 规划](Documentation/MacPlan.md)。

### 后续开发

| 任务 | 从这里开始 |
| --- | --- |
| 了解项目和下一步 | [AGENTS.md](AGENTS.md) · [交接记录](HANDOFF.md) · [开发路线](PROJECT_ROADMAP.md) · [待办](TASKS.md) |
| 修改播放器或规则 | [架构](ARCHITECTURE.md) · [规则引擎](RULE_ENGINE.md) · [MKV](Documentation/Matroska.md) · [播放复测](Documentation/PlaybackChecks.md) |
| 调整界面 | [设计规范](DESIGN_SYSTEM.md) · [图标源文件与界面对照](Documentation/Review.md#主屏图标) |
| 追查已知问题 | [功能对照](FEATURE_PARITY.md) · [决策](DECISIONS.md) · [进度](PROGRESS.md) · [变更](CHANGELOG.md) |

## 许可与声明

程序按 [GNU GPL 第 3 版](LICENSE) 提供，参考 Kazumi 2.5.1。独立规则仓库 KazumiRules 采用 [MIT 许可](Licenses/KazumiRules-MIT.txt)。应用使用自制图标和演示片。第三方商标、番剧图片、媒体与服务各有独立的权利和条款。请仅使用获授权的内容。软件按现状提供，在适用法律允许的范围内不作担保。

分发修改版或二进制前，请核对[项目声明与再分发要求](NOTICE.md)、[第三方归属](THIRD_PARTY_LICENSES.md)和[本机数据与联网说明](Documentation/Privacy.md)。反馈问题时，请移除个人资料、真实播放地址和访问凭据。
