# 用《暮色湖畔》体验本地追番

不需要账号、第三方规则或联网。只想看看手势和播放控件，在首页点“＋ → 播放测试片”。这段内置的《归鸟》没有音轨，也不写观看记录。要体验续看和选集，可以按[生成步骤](#在-mac-上重新生成)从源码生成两集，或使用单独提供的演示包。

若另有本机交付文件夹，可用系统播放器打开其中的 `Kazumi-Walkthrough.mp4`。也可查看[双端演示流程](Review.md#两集样片)。录屏约 42 秒，来自 iPhone 17 Pro Max 模拟器。剪去部分等待，延长了首尾画面的停留时间。

| 实录位置 | 操作 |
| --- | --- |
| 0:00 | 从首页进入“＋”，点“导入文件夹”，在“我的 iPhone”选择《暮色湖畔》。 |
| 0:10 | 确认视频顺序和同名 SRT，点“导入并播放”。 |
| 0:16 | 横滑预览第一集，停在原片第 19 秒，检查字幕。 |
| 0:19 | 打开选集，切到第二集《末班车》。 |
| 0:25 | 选择内嵌中文和英语音轨，横滑到原片第 16 秒。 |
| 0:34 | 从“继续观看”回到第二集，确认续播时间。 |

两集均为本项目用 Core Graphics 绘制的原创静音动画，每集 40 秒、1280 × 720、每秒 24 帧。第二集包含两条用于验证选择和记忆的数字静音音轨。

## 在 iPhone 或 iPad 上

1. 将压缩包保存到“文件”，轻点解压。回到 Kazumi 首页，点“＋ → 导入文件夹”，选择里面的“暮色湖畔”目录。确认两集顺序，保留“导入同名字幕”并导入。
2. 播放第一集《归鸟》。简体中文 SRT 会随视频一起导入。要看弹幕，在播放器点字幕按钮，选“导入弹幕 → 从‘文件’选取”，打开同目录的“第 1 集弹幕.json”。
3. 播放十几秒后退出，回到首页续播。再用选集切到《末班车》，或者打开自动连播，等第一集播放完毕。
4. 第二集是本地 MKV。导入时会在设备上制作系统可播放的 MP4 副本。打开字幕面板选择内嵌中文，并在日语和英语标签的 AAC-LC、FLAC 间切换。音轨都没有声音。返回第一集可检查字幕与弹幕是否仍在。
5. 在“媒体库 → 本地媒体 → 管理空间”移除应用内副本。解压的原文件仍在“文件”中。

## 在 Mac 上重新生成

在工程根目录按 [MKV 测试步骤](Matroska.md)构建 `.builds/VerifyMatroska`，再运行以下命令。生成工具不会覆盖同名的影片和整季目录。已有生成结果时，请先将它们另存到其他位置。

```sh
xcrun swiftc -O -swift-version 6 -module-cache-path .builds/swiftCache \
  Scripts/PlaybackFixture.swift -o .builds/PlaybackFixture
.builds/PlaybackFixture .builds/MoonTrain.mp4 --night
.builds/VerifyMatroska --demo
```

输出到 `.builds/Examples/暮色湖畔/`，包含两集、中文 SRT、弹幕 JSON 和体验说明。工具先生成第二集，验证视频取帧、两条音轨的完整采样数及字幕，再交付目录。第二集不会作为额外资源打入应用。可以直接用“文件”共享整个文件夹，也可以将目录压缩后传送。

### 测试实际压缩包

如果你刚解压 `Kazumi-Native.zip`，让 `Kazumi-Demo.zip` 和解压后的 `Kazumi-Native` 文件夹并排放置。在 `Kazumi-Native` 中执行下列命令，直接使用已有的 ZIP。

```sh
python3 Scripts/DemoPackage.py --archive ../Kazumi-Demo.zip --stage-tests
```

在原工作区，直接执行 `python3 Scripts/DemoPackage.py --stage-tests`。脚本先查找 `交付/Kazumi-Demo.zip`，再查找 `.builds/Deliverables/Kazumi-Demo.zip`。只有未指定地址且两个位置都没有压缩包时，才从前述生成目录打包。如果压缩包和生成目录都在，将逐个文件比对。省略 `--stage-tests` 可以只核对已有压缩包。

在同一工程中运行 KazumiTests 的 `SeasonExampleTests`。

`--stage-tests` 将核验过的文件放入仅供测试的 `KazumiTests/SeasonExample.plist`。它不纳入 Git，也不会进入正式应用。测试日志出现 `Season sample: verified ZIP contents` 表示用到了包里的实际内容。干净检出且未准备压缩包时，测试会用内置短片在模拟器上生成同结构的短样本，并单独标记。验证范围包括文件夹识别、两种容器入库、外挂字幕、弹幕、退出后从磁盘恢复进度、自动连播、切换内嵌轨道和回到第一集。

结束实包测试后，保留同一条命令中的压缩包路径，把 `--stage-tests` 换成 `--unstage-tests` 即可移除测试副本。脚本会先核对原始 ZIP 与副本。内容不符、路径为链接或没有 ZIP 时保留原文件。交付压缩包和正片不受影响。

## 使用系统选择器复测

在专用的全新模拟器里，把解压后的“暮色湖畔”直接放到“我的 iPhone”或“我的 iPad”下。目录内应有 5 个文件。使用已安装的模拟器名称，运行下面这条独立测试。

```sh
xcodebuild -project Kazumi.xcodeproj -scheme Kazumi -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
  -derivedDataPath .builds/PickerDerived -jobs 2 -parallel-testing-enabled NO \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) KAZUMI_PICKER_DEMO' \
  -only-testing:KazumiUITests/DocumentPickerTests/testOpenSeasonFromFiles test
```

这个用例实际打开系统「文件」，只在目录里同时找到两集时点“打开”。随后确认同名字幕并导入，横滑到《归鸟》约第 19 秒查看中文字幕，切到《末班车》选择内嵌中文和英语标签的 FLAC 音轨，再横滑到约第 16 秒，退出并重启，从首页继续。测试使用独立的媒体库，不需要 `--stage-tests`，不预填选择器结果。若失败，先核对文件名、文件所在层级和系统语言。验收截图保存在 Xcode 运行报告里，只在没有个人文档的模拟器上运行这个用例。
