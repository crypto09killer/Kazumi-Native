# 参与 Kazumi Native

欢迎从一个可以复现的问题开始。运行应用、提供复现步骤或补充测试都能帮助维护者定位问题。

## 选择开发入口

iPhone、iPad 和 Mac 在同一个 [Xcode 工程](Kazumi.xcodeproj)中开发，共用 [Core](Core/Package.swift)。整合期间按[基础检查](https://github.com/styxyyc/Kazumi-Native/pull/1)、[共享核心](https://github.com/styxyyc/Kazumi-Native/pull/2)、[版本管理](https://github.com/styxyyc/Kazumi-Native/pull/3)的顺序审阅。需要完整工程可从[含三项改动的分支](https://github.com/styxyyc/Kazumi-Native/tree/integration/apple-release-validation)检出。合并后统一以 main 为基础开 PR。旧 macos 分支和平台标签用于复现历史版本。

| 设备 | Xcode 方案 | 本地验收 |
| --- | --- | --- |
| iPhone / iPad | Kazumi | 分别运行 bash Scripts/CI/check.sh phone 和 bash Scripts/CI/check.sh pad |
| Mac（Apple 芯片） | KazumiMac | bash Scripts/CI/check.sh mac |

详见[构建与测试](DEVELOPMENT.md)、[共享核心决策](Documentation/AppleIntegration.md)、[必需检查](Documentation/CI.md)和[设计约定](DESIGN_SYSTEM.md)。

## 报告问题

先查阅[已知问题](KNOWN_ISSUES.md)和[现有反馈](https://github.com/styxyyc/Kazumi-Native/issues)。请写明设备、系统、应用版本与构建号、操作步骤、预期表现和实际结果。播放问题请注明本地或在线、发生在起播还是续播。请勿上传账号信息、签名材料、播放直链或原始日志。

## 提交修改

1. 每个 PR 聚焦一个问题。涉及数据格式或跨平台行为时，建议先开 Issue 讨论兼容性。
2. 所有平台在 Mac 上先运行 `xcrun swift test --package-path Core --scratch-path .builds/core --jobs 2`。首次构建应用前执行 `python3 Scripts/PrepareAssets.py`。修改共享代码时请同时验证移动端与 Mac。
3. 说明改动原因、测试环境和未验证的场景。布局改动请附脱敏截图。文档修改可运行 `python3 Scripts/CheckDocumentation.py`。
4. 提交前核对差异、[许可与归属](NOTICE.md)和[隐私说明](Documentation/Privacy.md)。使用 AI 辅助时请自行审阅并验证提交内容。
