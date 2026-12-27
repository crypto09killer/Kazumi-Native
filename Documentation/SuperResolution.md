# 超分辨率与画面处理

## 原版的实际处理

查阅 Kazumi 2.5.1 的[模式定义](https://github.com/Predidit/Kazumi/blob/3f28ae8b90579a71b5d28e3c7e588fb578c78566/lib/pages/player/controller/player_super_resolution.dart)、[着色器数组](https://github.com/Predidit/Kazumi/blob/3f28ae8b90579a71b5d28e3c7e588fb578c78566/lib/utils/constants.dart#L132-L178)、[播放器调用](https://github.com/Predidit/Kazumi/blob/3f28ae8b90579a71b5d28e3c7e588fb578c78566/lib/pages/player/controller/player_playback_controller.dart#L501-L551)与[实际的 GLSL 文件](https://github.com/Predidit/Kazumi/tree/3f28ae8b90579a71b5d28e3c7e588fb578c78566/assets/shaders)。

| 档位 | 上游传入 mpv 的处理链 |
| --- | --- |
| 仅锐化 | Anime4K Restore CNN S |
| 效率 | Clamp Highlights、Restore CNN M、Restore CNN S |
| 质量 | Clamp Highlights、Restore CNN VL |

上游有片段和计算着色器两套实现，计算模式还会针对 Android 选择移动版。抽查 Restore CNN S 与 VL 的输出宽高指令和卷积依赖，其特征图从输入的 MAIN 尺寸继承，负责画面修复。原版还有播放器自身的画面显示缩放。本工程没有移入上游着色器、卷积权重或 mpv。

## 本工程的选择

- 以 [AVVideoCompositing](https://developer.apple.com/documentation/avfoundation/avvideocompositing) 接入现有 AVPlayerItem。开启时使用 [VideoToolbox 低延迟超分处理器](https://developer.apple.com/documentation/videotoolbox/vtlowlatencysuperresolutionscalerconfiguration) 提供的机器学习模型，按系统对当前尺寸返回的实际倍率选择大于 1、最多 2 倍的输出。保留原音轨、字幕、播放速度、时间轴和文件本身。参考 [Apple 关于机器学习视频效果的技术介绍](https://developer.apple.com/videos/play/wwdc2025/300/)。
- [处理器](../Kazumi/Playback/ResolutionPipeline.swift)在独立 actor 中加载会话，准备好之后才替换原画合成路径。输入缓冲区有足够扩展边缘时直接使用，否则用 VTPixelTransferSession 传入满足模型要求的缓冲池。按请求顺序处理，输出池使用当前配置要求的宽高、像素格式和扩展边缘，保留原色彩附件。撤销操作后等待已取消的请求结束。
- [开关](../Kazumi/Playback/ResolutionControl.swift)默认关闭。仅在选项支持时出现，首次收到模型输出后才显示已启用。正在播放时连续 6 秒没有得到首帧、处理报错、设备温度达到系统 serious 或 critical 级别、画中画或外接播放时恢复原画。切集后重新判断，退出播放器后清除本次偏好。
- 范围限本机、无保护、单条视频轨、恒等变换、最高约 30 fps 的兼容 H.264 或 HEVC 视频。还需满足系统的视频合成与像素格式要求。网络流、HLS、带 HDR 或透明通道的内容、模拟器和系统未提供倍率的尺寸均沿用原画。SDK 直接在模拟器目标排除了这组类型。
- Metal 可以针对动画迁移卷积、纹理采样、色彩转换与中间缓存，需要单独核对模型权重与开源许可、分辨率变化、帧时和功耗。普通 Core Image 缩放和锐化只能作为常规图像过滤。Apple 的低延迟模型适用于实时需求，其风格与上游 Anime4K 不同。没有声称两者画质一致，未触发额外大模型下载。

## 复测

在支持此模型的 Apple 芯片 Mac 上，先从仓库根目录执行以下命令。原始和增强视频均使用项目自制静音短片，硬件差异会影响可选倍率。测试输出写入未跟踪的 .builds 目录。

```sh
mkdir -p .builds
xcrun swift Scripts/PlaybackFixture.swift .builds/Dusk-360.mp4 --360p
xcrun swift Scripts/PlaybackFixture.swift .builds/Dusk-480.mp4 --480p
xcrun swiftc -swift-version 6 -target arm64-apple-macos26.0 -O -D VERIFY_RESOLUTION -parse-as-library Kazumi/Playback/ResolutionPipeline.swift Kazumi/Playback/ResolutionControl.swift Scripts/VerifyResolution.swift -o .builds/VerifyResolution
.builds/VerifyResolution
.builds/VerifyResolution --480p --exercise-copy
.builds/VerifyResolution --soak
.builds/VerifyResolution --soak --480p
```

首次生成影片时目标文件应不存在。测试在实际的 AVPlayerItemVideoOutput 上采集输出，检查像素尺寸、不同帧的亮度采样、跳转时间及切回原画。单次测量代表本机运行记录。真机还需测试温控、接入与退出系统画中画、隔空播放和电池续航。
