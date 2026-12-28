# Kazumi Native 工程交接

## 打开项目

已构建的 [0.2.4 构建 8 未签名 IPA](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.4) 随 GitHub Release 提供。用户只需[下载、重签和侧载](../../使用说明.md#安装到设备)。以下步骤供源码开发者使用。

复测自动选源时，请先确认同集的备用视频已就绪，再检查短暂缓冲、持续断流和拖动进度后的行为。复测时请检查搜索第二页在详情滚动后返回的位置。启动页和四款图标资源均由 `Scripts/PrepareAssets.py` 补齐。

第一次从 GitHub 获取工程后，在根目录执行 `python3 Scripts/PrepareAssets.py`。这会从设计源文件重建应用所需的 52 个 PNG。加上 `--concepts` 可同时重建历史方案，共 77 个文件。随后打开 [Kazumi.xcodeproj](../../Kazumi.xcodeproj)，选择共享 scheme **Kazumi**。部署目标为 iOS 和 iPadOS 27.0。本地 [KazumiCore 包](../../Core/Package.swift)随工程提供，无需 Flutter、账号或自建服务即可播放本机文件。编译和测试入口见[开发指南](../../DEVELOPMENT.md)，用户操作见[使用说明](../../使用说明.md)与[演示步骤](../../Documentation/Demo.md)，界面可按流程查看[对照页](../../Documentation/Preview.html)或[双端实拍](../../Documentation/Review.md)。

源码分支不含安装包、完整测试图库、开发者凭据或用户数据。另行提供的本地工程根目录的 `交付` 用于放置本次导出的文件，按版本保留需要的包。独立源码压缩包不会嵌套其他安装包。复核交付版时可按[复测模拟器应用](../../Documentation/PlaybackChecks.md#复测解压后的模拟器应用)让独立的测试程序直接操作已经解压的应用。

## 当前版本

移动端版本为 0.2.4，构建号 8，沿用应用标识 `app.kazuminative.viewer`。本版新增播放期间预备同集备用线路、按卡顿点接续播放和透明底启动过渡。测量方法与恢复条件见[规则说明](../../RULE_ENGINE.md#匹配和换线)，结果见[验证记录](../../TEST_REPORT.md)。真机重签、升级保留数据和实际流量与功耗需按[设备清单](../../Documentation/DeviceValidation.md)复核。

后续优先实测真机画中画、后台音频、锁屏和真实媒体。设备与外部服务的待验项分开记录，避免把模拟器表现推算到硬件上。准备工程的 Xcode 环境需要 iOS 27 SDK，工程没有固定团队。

## 代码分布

- `Kazumi/App` 负责导航、展示来源和播放器、处理文件与快捷操作。iPhone 使用标签导航，iPad 根据窗口宽度切换侧栏。首页和详情的布局在 `Browse`。
- `Core/Sources` 包含公开资料、规则格式、媒体库、进度、字幕弹幕、同步和容器解析。共享包使用 Swift Testing，iOS 的系统集成与操作测试分别在 `KazumiTests` 和 `KazumiUITests`。
- 播放由 `PlaybackSession` 管理，`AppleEngine` 使用 AVPlayer，`PlayerView` 组合画面、字幕弹幕、手势和系统控件。打开线上来源前先读 [规则文档](../../RULE_ENGINE.md)与[联网说明](../../Documentation/Privacy.md)。真实第三方来源可用性独立于格式兼容性。
- 本地视频通过系统文件选择器导入应用内副本。按集号匹配的字幕与媒体使用同一次编号。MKV 支持范围和非破坏性移除流程见[工程架构](../../ARCHITECTURE.md)。正式包不含测试账号、测试端口或第二集演示素材。

## 复测顺序

1. 先运行核心包离线测试。需要复测公开 API 或 KazumiRules 索引时，再按[开发指南](../../DEVELOPMENT.md)指定环境变量。归档规则使用本地样本验证，测试不会依次向这些站点发送搜索。
2. 系统集成和界面测试按设备串行运行。本阶段回归用常规字号，历史辅助功能测试仍可单独运行。为覆盖 HLS、下载、同步和投屏，先启动 [本机回环服务](../../DEVELOPMENT.md#运行含真实系统播放器的测试)。缺少服务时部分用例会跳过。测试用的临时凭据和媒体不应留在用户资料中。
3. 复查缺集处停播、手动切集、旋转、续播、切换音轨、缓冲恢复和管理空间。长时间测试见[播放器检查](../../Documentation/PlaybackChecks.md)。最新可复现结果和限制见[测试记录](../../TEST_REPORT.md)与[已知问题](../../KNOWN_ISSUES.md)。
4. 如需真机安装，按[设备验收](../../Documentation/DeviceValidation.md)选择开发团队并配对设备。优先确认锁屏、画中画、后台、AirPlay、能耗和真实媒体兼容性。登录同步及第三方服务使用单独的测试账号和获准的资料。

## 维护约定

- 根目录两份中文需求作为脱敏历史存档，范围以[路线](PROJECT_ROADMAP.md)和用户后续要求为准。上游参考资料在忽略的 `.reference` 中，构建和临时输出在 `.builds` 中。独立源码包不需要这两个目录。
- 如本地存在评审文件，每完成一个小阶段或提交前查看 `.local/review_feedback.md`。保留作者原文，按复现结果和目标判断建议，不把意见箱、个人媒体、账号、签名资料或规则运行数据纳入 Git。
- 主图标为 `Kazumi/Kazumi.icon` 中的暖霞琥珀，三套备用图标在 `Kazumi/AlternateIcons`。在设置中选择，当前勾选从系统读取。更新步骤见[主屏图标](../../Documentation/Review.md#主屏图标)。文档图不参与构建，上传前须复核图中内容和元数据。
