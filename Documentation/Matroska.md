# 在本机导入 MKV

从首页点“＋”，选择视频或整个文件夹。也可以从“文件”交给 Kazumi 打开。确认导入后，应用在本机生成 MP4 播放副本，保留原文件和原文件名。等待处理时请让应用留在前台。点“取消导入”可以放弃这一批。播放时点字幕按钮，同时选择配音与内嵌字幕。片单和进度仍按原来的作品、集号保存。

## 能打开哪些文件

| 文件内容 | 当前处理方式 |
| --- | --- |
| 一路 H.264 或 HEVC | 保留压缩视频包，不重新编码。最终解码能力取决于设备、分辨率和编码规格。 |
| 无音轨，或最多六条 AAC-LC、FLAC 音轨 | 可混合两种编码。保留已编码的音频和语言，在播放页切换。 |
| FLAC 的范围 | 16 或 24 位，单声道或立体声，采样率 8 到 192 kHz，固定块长，从第 0 帧连续编号。末帧可以较短。系统需能解码该规格。 |
| 最多十二条 UTF-8、WebVTT、ASS 或 SSA 文字字幕 | 保留对白与起止时间，重叠对白分行显示。忽略字体、位置、动态效果和绘图。 |
| 专辑封面、附件、章节、字体和标签 | 播放副本不包含这些附件及章节。 |
| 图片字幕、DTS、Opus、多声道或可变块长 FLAC、HE-AAC、加密或带轨道压缩的文件 | 检测到不兼容的启用轨道会停止本次导入，以免悄悄丢失声音或字幕。 |

只处理用户选取的本地文件，包含从文件服务取回的完整文件。在线视频直链不会先下载整部影片再换封装。导入期间需要临时空间存放输入文件及输出文件，普通完成和取消会清除中间文件。写入 MP4 前根据压缩音视频的总量检查[设备可用空间](https://developer.apple.com/documentation/foundation/checking-volume-storage-capacity)。估计值不含封装与文字额外开销，可用空间也可能变化。空间不足时可到“媒体库 → 本地媒体 → 管理空间”移除旧副本。

## 实现与保护

- 参考 [Matroska 规范](https://www.rfc-editor.org/rfc/rfc9559.html)和[编码映射](https://www.matroska.org/technical/codec_specs.html)。本地 Swift 包只读取有界文件，索引单个 Segment、簇和数据包。识别三种合包方式。拒绝无法重建的时间轴、截断帧和未知长度的子结构。不会加载外部片段或执行附件。
- 单文件限 128 GiB，最多 200 万个包，单帧限 24 MiB。按帧读取图像与声音。对白在转换前按时间边界分段，单轨输出限 8 MiB，所有轨道的字幕总量限 16 MiB、18 万个样本。输入侧还有结构、字符长度和重叠数限制。
- 使用 [AVAssetWriter](https://developer.apple.com/documentation/avfoundation/avassetwriter) 与 [SampleBufferReceiver](https://developer.apple.com/documentation/avfoundation/avassetwriterinput/samplebufferreceiver) 写入各轨，标记同步帧并重建解码时间，用[互斥组](https://developer.apple.com/documentation/avfoundation/avassetwriterinputgroup)表达可选音轨和字幕。系统写入如持续 25 秒无进展，只重试一次。完成后检查可播放标志、轨道数量和首帧解码，再把完整副本登记到媒体库。
- 视频使用原始显示时间。音频时钟按每帧实际样本数还原毫秒时间戳的取整误差。[Apple 对 AAC 前导采样的处理](https://developer.apple.com/documentation/quicktime-file-format/the_timing_and_synchronization_problem)会影响最终可读的 PCM 样本数。验证时分别比对压缩音频与解码结果。
- FLAC 按 [RFC 9639](https://www.rfc-editor.org/rfc/rfc9639.html) 读取 STREAMINFO 和帧头，核对编号、声道、采样率、帧头校验和、末帧长度及可用的采样总数。按 [Xiph 的 MP4 映射](https://github.com/xiph/flac/blob/master/doc/isoflac.txt) 仅把 STREAMINFO 放入 dfLa。输出前通过系统读回各 FLAC 音轨的首段 PCM。这里不对整部片的每个音频样本做解码验证。

## 如何复测

在 Xcode 的 Kazumi scheme 里运行 KazumiTests 中的 MatroskaTests 和 KazumiUITests 中的 MatroskaUITests。测试仅在调试模拟器里生成输入文件，不依赖公网片源或个人媒体。在 Mac 上也可以复验 H.264 和 HEVC。以下命令使用 Xcode 27.3 的 Swift 包构建目录，在工程根目录执行。

```sh
xcrun swift test --package-path Core --scratch-path .builds/core
xcrun swiftc -swift-version 6 -parse-as-library -DDEBUG -module-cache-path .builds/swiftCache \
  -I .builds/core/out/Products/Debug \
  -Xcc -fmodule-map-file=.builds/core/out/Intermediates.noindex/GeneratedModuleMaps/CXPath.modulemap \
  -L .builds/core/out/Products/Debug -lKazumiCore -lxml2 \
  Kazumi/Services/Matroska*.swift Scripts/VerifyMatroska.swift -o .builds/VerifyMatroska
.builds/VerifyMatroska
.builds/VerifyMatroska --hevc
.builds/VerifyMatroska --flac16 --mono
.builds/VerifyMatroska --flac16
.builds/VerifyMatroska --flac --mono
.builds/VerifyMatroska --hevc --flac
.builds/VerifyMatroska --episode --flac
.builds/VerifyMatroska --episode --hevc --flac16 --mono
```

加上 `--episode` 会复用原始视频的 36 组带重排帧的画面和字幕，连续编码完整的 24 分钟数字静音，检查 34,560 个视频包、16 个乱序取帧点和两条轨道的完整 PCM 计数。用于验证时间轴和封装，不会强制实时播放 24 分钟。

输入来自随应用提供的原创短片《暮色湖畔》。两条不同语言标签的音轨均为数字静音。第一条是 AAC，第二条默认使用 AAC，传入 `--flac16` 或 `--flac` 后改用 16 或 24 位 FLAC，`--mono` 把 FLAC 改为单声道。主机上的 HEVC 用例由系统从该短片另行生成。上述测试覆盖写入、解码、跳转、音轨与字幕选择，无法评价真实配音的听感、长片的音画同步或真机耗电。
