# Apple 持续集成

## 通过 PR 合入 main

每个完整目标用一个独立分支和一个 PR。向 `main` 提交后，检查变更与评审，等 GitHub Actions 的 **Documentation and validation** 通过再合入。在途评审优先。等待期间可在独立本地分支推进无冲突的工作，前一单合入后再移植到最新 `main` 并单独提 PR。不同会话各自维护独立分支。出现问题时可通过单独的回退 PR 撤销对应变更。

[main 规则集](https://github.com/styxyyc/Kazumi-Native/rules/30714024)要求通过 PR 并通过上述唯一必需检查。审批人数为 0，允许单人维护。保留 Repository Admin 仅在 PR 内手动绕过的权限，供确有必要的紧急修复使用。日常开发不使用绕过，不直推 `main`。工作流只有读取源码的权限，不会合并、改规则或发布。

## 哪些任务会运行

[Apple 工作流](../.github/workflows/apple.yml)按事件分工。所有 PR 都有 Linux 检查，不按文件类型过滤。

| 事件 | 执行内容 |
| --- | --- |
| PR、合并队列 | Linux 执行文档检查和 Scripts/CI 全部 Python 单测。目标约 20 秒，实际时间取决于队列。无需 Mac。 |
| 推送至 main | 先做相同的 Linux 检查，再运行 Swift offline。成功后，手机、平板与 Mac 在后台分别运行，最多同时执行两项。后续合入保留每个提交的结果。 |
| 手动运行 | 同样执行完整检查。仅勾选 network 时另行访问公开接口。 |
| 版本标签 | 运行完整检查，汇总通过后额外核验发布产物。产物保留 7 天。 |

`Apple CI Gate` 在主线、手动和标签工作流中汇总文档、Swift 与三端结果。未执行、失败或被取消的必要任务均不计为通过。PR 页面上的 Linux 绿灯只说明文档与脚本通过。

### 主线失败优先处理

合入后查看对应提交的 [Actions 运行](https://github.com/styxyyc/Kazumi-Native/actions/workflows/apple.yml)。触发者可启用 GitHub 的[失败通知](https://docs.github.com/en/actions/monitoring-and-troubleshooting-workflows/notifications-for-workflow-runs)。发现实际编译、测试或工作流失败时，暂停合入新功能。下一笔优先提交修复或回退，记录日志、受影响平台和定向复测，再核对修复后主线。没有分配机器的任务记为未执行，保留原始记录。

## 发版前最多排队 15 分钟

在已获发布授权的前提下，核对候选提交的主线结果。三端全绿时按[发布指南](Releases.md)继续。如果缺少托管机器，可在同一提交上并行准备本机标准验收。排队满 15 分钟且仍未分配时，以通过的同一提交本机结果放行并记录，不再为等待机器反复重试。已启动的测试应检查实际结果。执行超时、人工取消、真实失败和缺少证据均不能使用此路径。

在可信且干净的检出中同步 `origin/main` 并检出待发提交。先运行本机验收，再用已登录的 GitHub CLI 核对该提交的 main 推送运行编号。

```sh
python3 Scripts/CI/capacity.py local
RUN_ID=$(gh run list --workflow apple.yml --branch main --event push --commit "$(git rev-parse HEAD)" --limit 1 --json databaseId --jq '.[0].databaseId')
python3 Scripts/CI/capacity.py release "$RUN_ID"
```

[本机验收](../Scripts/CI/capacity_local.py)包含文档、脚本、Swift、Mac 无窗口回环、手机和平板模拟器，结果保存在 `.builds/ci-evidence`。[排队复核](../Scripts/CI/capacity.py)只读 GitHub，核对提交、文件树和日志。等待时间取最长单项，多个同时排队的作业不相加。仍排队的作业须无机器、无执行步骤。已取消的作业还须有 GitHub 明确的未分配注释。Swift 未分配时，下游三端也未执行。

在发布记录写明提交、运行链接、未分配的作业和时长、本机结果、Mac 图形宿主等未覆盖项。按版本要求核对升级、回退、可复现产物及签名。此命令不创建标签或发布，也不改写托管检查结果。

## 运行环境和故障处理

两种 Mac 运行器均为 GitHub 托管的 Apple 芯片环境。无需登记或长期启动个人 Mac。整合版只维护 arm64 架构。

- 核心包和可选的公开服务抽检使用 [macos-26](https://docs.github.com/en/actions/reference/runners/github-hosted-runners#standard-github-hosted-runners-for-public-repositories)。[该托管镜像](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)提供 Xcode 26 系列。核心检查不编译应用图标。
- 手机、平板、Mac 应用及发布核验使用 GitHub 的 [xcode-27 托管镜像](https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/)。移动端需要 iOS 27 模拟器，两个应用还需要编译同一份 `Kazumi.icon`。Mac 最低部署目标仍是 macOS 26.0。平台任务独立列出，未分配机器时可单独重跑受影响作业。

[托管 Mac 构建记录](https://github.com/styxyyc/Kazumi-Native/actions/runs/52355384775/job/161935004885)显示 Xcode 26.6 已生成主图标蒙版，随后 `actool` 无法打开 `Kazumi.icon`。这是实际的资源编译失败，不能按排队问题处理。排查时确认所选 Xcode 版本、图标资源和宿主测试结果，保留图标校验。

日志列出实际 Xcode、SDK 和模拟器运行时。平台测试只使用测试资料。Mac 图形宿主只允许在 GitHub 托管的隔离作业中显式启用，参见 [runner 环境字段](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts#runner-context)。

1. 长时间排队先核对账户的 Actions 使用额度、并发占用、[GitHub 服务状态](https://www.githubstatus.com/)与[托管镜像](https://github.com/actions/runner-images)。若作业步骤为空、运行器为空且注释显示未能分配托管机器，在该次 Actions 运行页等待容量恢复后仅重跑受影响的作业及其下游。队列等待与作业开始后的执行超时分开看。一次完整检查的平台矩阵最多同时运行两项，减少同时排队的任务。新包仅支持 Apple 芯片，保留旧版的安装和回退说明。
2. 镜像下线或 SDK 缺失时，在独立分支验证可提供同一 SDK 和运行时的替代托管镜像。需要改成自托管时应另行评审，只使用隔离、一次性、无个人数据和签名材料的机器，先在测试仓库验证。避免将个人桌面注册成公开 PR 的运行器。保留检查名和来源，禁止将未执行写成成功。

## 验收记录

以下为旧版 PR 门禁的历史记录。首次移动端[基线检查](https://github.com/styxyyc/Kazumi-Native/actions/runs/52317632997)通过。随后[故障演练](https://github.com/styxyyc/Kazumi-Native/actions/runs/52324131989)中，[Swift 日志](https://github.com/styxyyc/Kazumi-Native/actions/runs/52324131989/job/161826092998)定位到第 6 行的故意失败断言。平台任务跳过，[Apple CI Gate](https://github.com/styxyyc/Kazumi-Native/actions/runs/52324131989/job/161829942407)失败。GitHub 返回该检查为必需且 PR 合并状态为 BLOCKED。演练未尝试合并。现行 PR 必需检查见上文。
