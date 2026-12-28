# Apple 持续集成

[工作流](../.github/workflows/apple.yml)在 PR、合并队列、手动运行和版本标签上触发。检查项 Apple CI Gate 始终在 Linux 上汇总结果，供 main 的 GitHub Actions 必需检查使用。它没有基于路径的工作流级过滤，避免某类改动永远收不到结果。

## 通过 PR 合入 main

日常按一个完整小目标、一个独立分支、一个 PR 串行推进。从最新的 `main` 建分支，向 `main` 提交 PR。复核最新提交，等适用的检查和 `Apple CI Gate` 全部通过再合入。合入后同步 `main`，再开下一个分支。管理员和开发代理也遵循这一流程，不直接推送 `main`。三端整合是一次性过渡，依次合入 [#1](https://github.com/styxyyc/Kazumi-Native/pull/1)、[#2](https://github.com/styxyyc/Kazumi-Native/pull/2)、[#3](https://github.com/styxyyc/Kazumi-Native/pull/3)，之后不再堆叠开发分支。

[main 规则集](https://github.com/styxyyc/Kazumi-Native/rules/30714024)要求由 GitHub Actions 提供 `Apple CI Gate`。仅仓库管理员（Repository Admin）有权在 PR 内手动绕过（For pull requests only）。工作流不执行绕过。

- 仅在紧急修复，或 GitHub 托管运行器长时间排队、发生故障时，才考虑例外。先在本机验证 PR 的最新提交，核对差异，并在 PR 记录原因、提交 SHA、相关运行链接、本机结果及未覆盖项。提交变化后重新验证。
- 先排除代码、测试和工作流本身的失败。因容量问题未执行的作业仍按未执行记录。托管服务恢复后补跑受影响的检查，保留原有规则和必需检查。

## 哪些任务会运行

- 只改根目录的 Markdown 或 Documentation 下的 Markdown、PNG、JPG、WebP、GIF 时，Linux 仍执行文档检查、Python 回归和必需检查。Swift 和应用任务都显示跳过。许可声明、脚本、未知文件、空差异、源码移入文档目录以及无法确定范围的请求按代码处理。
- 其他变更要求文档、Swift 离线测试、全部适用平台成功。任一必要作业失败、取消、漏跑或状态不符合范围都会阻止通过。平台列表由 [scope.py](../Scripts/CI/scope.py) 给出。合并队列、手动运行和发布标签始终做完整检查。
- 网络任务仅在手动勾选后访问公开接口。发布标签还要求独立校验产物，未接入打包脚本时将失败。CI 无发布和合并权限。

## 运行环境和故障处理

两种 Mac 运行器均为 GitHub 托管的 Apple 芯片环境。无需登记或长期启动个人 Mac。整合版只维护 arm64 架构。

- 核心包和可选的公开服务抽检使用 [macos-26](https://docs.github.com/en/actions/reference/runners/github-hosted-runners#standard-github-hosted-runners-for-public-repositories)。[该托管镜像](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)提供 Xcode 26 系列。核心检查不编译应用图标。
- 手机、平板、Mac 应用及发布核验使用 GitHub 的 [xcode-27 托管镜像](https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/)。移动端需要 iOS 27 模拟器，两个应用还需要编译同一份 `Kazumi.icon`。Mac 最低部署目标仍是 macOS 26.0。平台任务独立列出，未分配机器时可单独重跑受影响作业。

[托管 Mac 构建记录](https://github.com/styxyyc/Kazumi-Native/actions/runs/52355384775/job/161935004885)显示 Xcode 26.6 已生成主图标蒙版，随后 `actool` 无法打开 `Kazumi.icon`。这是实际的资源编译失败，不能按排队问题处理。排查时确认所选 Xcode 版本、图标资源和宿主测试结果，保留图标校验。

日志列出实际 Xcode、SDK 和模拟器运行时。平台测试只使用测试资料。Mac 图形宿主只允许在 GitHub 托管的隔离作业中显式启用，参见 [runner 环境字段](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts#runner-context)。

1. 长时间排队先核对账户的 Actions 使用额度、并发占用、[GitHub 服务状态](https://www.githubstatus.com/)与[托管镜像](https://github.com/actions/runner-images)。若作业步骤为空、运行器为空且注释显示未能分配托管机器，在该次 Actions 运行页等待容量恢复后仅重跑受影响的作业及其下游。队列等待与作业开始后的执行超时分开看。每个 PR 的平台矩阵最多同时运行两项，减少同时排队的任务。新包仅支持 Apple 芯片，保留旧版的安装和回退说明。
2. 镜像下线或 SDK 缺失时，在独立分支验证可提供同一 SDK 和运行时的替代托管镜像。需要改成自托管时应另行评审，只使用隔离、一次性、无个人数据和签名材料的机器，先在测试仓库验证。避免将个人桌面注册成公开 PR 的运行器。保留检查名和来源，禁止将未执行写成成功。

## 验收记录

首次移动端[基线检查](https://github.com/styxyyc/Kazumi-Native/actions/runs/52317632997)通过。随后[故障演练](https://github.com/styxyyc/Kazumi-Native/actions/runs/52324131989)中，[Swift 日志](https://github.com/styxyyc/Kazumi-Native/actions/runs/52324131989/job/161826092998)定位到第 6 行的故意失败断言。平台任务跳过，[Apple CI Gate](https://github.com/styxyyc/Kazumi-Native/actions/runs/52324131989/job/161829942407)失败。GitHub 返回该检查为必需且 PR 合并状态为 BLOCKED。演练未尝试合并。修复后应在 PR 最新提交上重新核对所有适用检查。
