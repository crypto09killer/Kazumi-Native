# 参与 Kazumi Native

欢迎从一个可以复现的问题开始。运行应用、提供复现步骤或补充测试都能帮助维护者定位问题。

## 选择目标分支

| 平台 | PR 目标 | 开发资料 |
| --- | --- | --- |
| iOS / iPadOS | `main` | [构建与测试](DEVELOPMENT.md) · [架构](ARCHITECTURE.md) · [设计](DESIGN_SYSTEM.md) |
| macOS | [macos](https://github.com/styxyyc/Kazumi-Native/tree/macos) | [构建与测试](https://github.com/styxyyc/Kazumi-Native/blob/macos/DEVELOPMENT.md) · [验证记录](https://github.com/styxyyc/Kazumi-Native/blob/macos/TEST_REPORT.md) |

## 报告问题

先查阅[已知问题](KNOWN_ISSUES.md)和[现有反馈](https://github.com/styxyyc/Kazumi-Native/issues)。请写明设备、系统、应用版本与构建号、操作步骤、预期表现和实际结果。播放问题请注明本地或在线、发生在起播还是续播。请勿上传账号信息、签名材料、播放直链或原始日志。

## 提交修改

1. 每个 PR 聚焦一个问题。涉及数据格式或跨平台行为时，建议先开 Issue 讨论兼容性。
2. 移动端在 Mac 上可先运行 `xcrun swift test --package-path Core --scratch-path .builds/core --jobs 2`。首次构建应用前执行 `python3 Scripts/PrepareAssets.py`。Mac 端请按对应分支的指南验证。
3. 说明改动原因、测试环境和未验证的场景。布局改动请附脱敏截图。文档修改可运行 `python3 Scripts/CheckDocumentation.py`。
4. 提交前核对差异、[许可与归属](NOTICE.md)和[隐私说明](Documentation/Privacy.md)。使用 AI 辅助时请自行审阅并验证提交内容。
