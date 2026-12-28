# Apple 版本、安装与回退

当前仓库中的整合版本是开发候选。仅在发布页列出对应标签、提交和校验清单后，才按新版本下载安装。开发分支不改变已经发布的附件。

## 0.2.4 历史包

**Mac 0.2.4 曾挂在 [v0.2.3 发布页](https://github.com/styxyyc/Kazumi-Native/releases/tag/v0.2.3)。该页自动生成的源码属于移动端 0.2.3。** 复现 Mac 时请选择 [macos-v0.2.4](https://github.com/styxyyc/Kazumi-Native/tree/macos-v0.2.4) 或附件中名称带 Source 的 Mac 压缩包。旧标签原样保留。

| 平台与安装包 | 版本和构建号 | 对应源码提交 | 最低系统和架构 | 签名 | SHA-256 |
| --- | --- | --- | --- | --- | --- |
| [iPhone / iPad · IPA](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.4/Kazumi-0.2.4-build8-Unsigned.ipa) | 0.2.4 (8) | [0874876840b137070dd2972c91b07dc9f4853ac4](https://github.com/styxyyc/Kazumi-Native/tree/0874876840b137070dd2972c91b07dc9f4853ac4) | iOS / iPadOS 27.0，arm64 | 未签名 | 4998178f7e4bc4d2284de7ddaed14193c61bb1260dd31cf23c7ec23ff5e4a433 |
| [Mac · DMG](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4.dmg) | 0.2.4 (7) | [d72d556700e5aab981873a798c380e8d12196d63](https://github.com/styxyyc/Kazumi-Native/tree/d72d556700e5aab981873a798c380e8d12196d63) | macOS 26.0，arm64 和 x86_64 | ad hoc，未公证 | 6b8a6382289b42855093ec721e035f356cab6aaea17fb0884a080df507b888ca |
| [Mac · ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4.zip) | 0.2.4 (7) | [d72d556700e5aab981873a798c380e8d12196d63](https://github.com/styxyyc/Kazumi-Native/tree/d72d556700e5aab981873a798c380e8d12196d63) | macOS 26.0，arm64 和 x86_64 | ad hoc，未公证 | 503657d0a1f0d9dd8f1b8a008084f0e52e8d3c8f97af8e696209c3ed5c511adf |

历史 [Mac 源码附件](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4-Source.zip) 的 SHA-256 为 c938b55502b87d7f6cb53e54b1ccb4d6434b5f4d60ddf6f1bcb203e42918c4f0。历史校验清单见 [IPA](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.4/Kazumi-0.2.4-build8-Unsigned.ipa.sha256) 和 [Mac](https://github.com/styxyyc/Kazumi-Native/releases/download/v0.2.3/Kazumi-macOS-0.2.4-SHA256SUMS.txt)。

## 选择和核验新包

1. iPhone 和 iPad 共用 iOS-iPadOS 的 Unsigned.ipa。用自己的有效签名安装，先校验原包，重签后文件摘要会改变。Mac 任选 AdHoc.dmg 或 AdHoc.zip，退出旧版后将 Kazumi 拖入「应用程序」。
2. 用终端运行 shasum -a 256 文件名，与发布说明相同文件名的摘要逐字比对。如已下载全部附件，将它们放入同一个目录后运行 shasum -a 256 -c SHA256SUMS.txt。如果摘要不符请停止安装。
3. 「设置 → 关于」显示实际版本和构建号，由发布脚本构建时还显示提交前 12 位。完整 SHA 在 Release.json、发布说明及应用 Info.plist 的 KazumiSourceCommit 字段中。源码 ZIP 来自同一提交。
4. **Mac 使用临时签名，未经 Apple 公证，Intel 尚无实机验证。** 系统可能阻止启动。保持系统防护开启，可从可信源码构建。若要正式分发，维护者须单独准备 Developer ID 身份、评估沙盒权限和强化运行时、签名所有切片及内嵌组件、完成 Apple 公证与票据附加，再在干净系统验证 Gatekeeper。当前脚本只接受临时签名和未签名 IPA，不接触发布证书。

## 升级前后

- 全新安装先检查媒体库和历史为空，偏好为默认值。导入自己的两集视频，收藏作品，切到第 2 集，记录播放位置，切换一个播放偏好并重启。
- 升级前导出媒体库并保留视频原件、当前安装包及重要偏好的记录。先在隔离资料库试导入，预览追番、喜爱、分组和历史的差异，再按需合并。备份刻意排除本机文件、播放地址、搜索历史和来源绑定。账号、规则、系统偏好、下载包及同步记录需另行管理。
- 使用相同的应用标识、签名身份与原有容器覆盖安装，勿先卸载。复查作品、追番、文件是否可播放、续播集数与位置、偏好。Mac 关闭后重开再查一次。新签名或标识可能创建新容器。
- 本轮沿用原有媒体库格式。回退前先停止同步、退出应用并另存当前数据。优先恢复升级前的副本。只在独立容器中尝试旧版本读取新数据，不要直接用旧版覆盖唯一副本。备份不会还原已删除的视频，也不会撤销已写入外部服务的更改。

## 开发者验证

[Versions.xcconfig](../Config/Versions.xcconfig) 是两端共用的营销版本与构建号配置。构建号递增，开发演练不占用发布标签。单独发布选择 ios-vX.Y.Z 或 macos-vX.Y.Z。只有相同提交同步发布时才使用 vX.Y.Z。保留所有旧标签，避免移动或覆盖。所有标签均要求三段 ASCII 十进制版本号。

在包含完整标签和历史的干净检出中操作。下例仅作本地演练，不创建 Git 标签。检查程序会拒绝覆盖已有输出目录。

```sh
python3 Scripts/CI/release.py build --tag v0.2.5 --rehearse
python3 Scripts/CI/release.py verify --tag v0.2.5 --rehearse
```

脚本用 git archive 导出目标提交，逐文件比对 Git 树，解压到全新的临时目录，生成资源并从中构建。完成后抽查程序集和资源，检查绝对构建路径泄露，验证可执行文件、签名、版本、构建号、最低系统、设备系列、实际架构和提交。ZIP 与 DMG 均解包核对，清单不允许未列明文件。输出位于 .builds/rehearsal，指定 --output 可另选目录。

正式标签校验省略 --rehearse，要求标签解析到当前提交。GitHub 同时检查事件中的标签和 SHA。输出位于 .builds/release。CI 只保存校验后的短期附件。维护者复核 ReleaseNotes.md 后可将说明作为发布正文，附上全部安装包、对应源码、Release.json、ReleaseNotes.md 和 SHA256SUMS.txt。

从发布记录重建时，先核对完整提交，独立检出该 SHA 并取回对应标签。重复构建到不同的空目录，核对来源、目标、最低系统、权限和资源。构建时间、签名及磁盘映像标识可能不同，不要求独立构建出的压缩包逐字节相同。各次构建分别依据对应清单校验。

实际测试覆盖与缺项见[测试报告](../TEST_REPORT.md)。
