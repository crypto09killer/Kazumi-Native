# 复测播放器

## 复测解压后的模拟器应用

适用于 Apple 芯片 Mac、Xcode 27.3 和另行导出的 `Kazumi-Simulator.zip`。把 ZIP 解压到本机，使用一台没有个人资料的测试模拟器。运行会更新这台模拟器中同一标识的 Kazumi。先在工程根目录构建测试程序，再把测试目标指向解压后的应用。将下面的 `设备UDID` 和应用位置改为本机对应值。

```sh
dest='platform=iOS Simulator,id=设备UDID'
app='/解压目录/Kazumi.app'
xcodebuild -project Kazumi.xcodeproj -scheme Kazumi -configuration Debug \
  -destination "$dest" -derivedDataPath .builds/Smoke -jobs 2 build-for-testing
python3 Scripts/ReleasePlayback.py \
  .builds/Smoke/Build/Products/Kazumi_iphonesimulator*.xctestrun \
  "$app" .builds/ReleasePlayer.xctestrun
xcodebuild test-without-building -xctestrun .builds/ReleasePlayer.xctestrun \
  -destination "$dest" -parallel-testing-enabled NO \
  -only-testing:KazumiUITests/KazumiUITests/testPlayer
```

脚本只新建测试配置，不会覆盖文件。换设备可复用配置，换应用或重建测试程序后请指定新配置文件名。配置里只有一个界面用例，它从首页打开内置短片，暂停后旋转屏幕，核对快进、快退、进度条，打开播放选项再返回首页。正式应用没有调试专用片源或测试媒体库。运行结束请核对 Xcode 显示已执行并通过 1 项。

## 连续播完一集

在工程根目录执行。需要安装目标机型的模拟器。正常的 Product → Test 使用 80 秒的视频，播放开头约 7 秒后跳到结尾前 4 秒。下面的命令单独运行正常速度的 24 分钟版本。iPad 使用本机安装的 iPad Air 11 英寸 (M4) 模拟器替换目标名称，也可用 `platform=iOS Simulator,id=设备的UDID`。

```sh
xcodebuild -project Kazumi.xcodeproj -scheme Kazumi -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
  -derivedDataPath .builds/Endurance -parallel-testing-enabled NO \
  -only-testing:KazumiTests/PlaybackEnduranceTests -test-timeouts-enabled NO \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) KAZUMI_EXTENDED_PLAYBACK' test
```

如果同型号装有多个系统版本，可先用 `xcrun simctl list devices available` 查看名称和 UDID。每次只测一台设备。该项不需要网络或账号。

- 运行时使用系统无转码导出，把工程中的原创静音短片《暮色湖畔》接续 36 次，生成一个 24 分钟的 MP4。测试通过应用的导入、媒体库和播放会话进入 AVPlayer。标记完成前不会主动跳转或加速。结束后清理临时片源、副本与测试资料。
- 每约两秒读取播放时间和最近的解码像素，检查显示时间是否前进。对亮度平面稀疏取样，验证输出内容有变化。每分钟直接从磁盘读取进度，检查写入是否倒退、是否落后超过 20 秒。片尾重新读取完成状态和时长。
- 同时记录测试进程的历史驻留内存峰值。调试模拟器和 XCTest 宿主会影响结果。该指标不能代替真机能耗、发热、内存分配分析、完整的丢帧统计或长期内存泄漏诊断。测试没有覆盖真实配音、HDR 或高码率网络负载。

## 连接与播放恢复

在 Xcode 的 Test Navigator 里运行以下用例。受控测试使用独立的调试资料。测试脚本只向模拟器提供本机生成的素材，不访问视频站点。

- `RulePlaybackTests` 验证地址解析超时、取消后迟到的结果、切换失败、暂停重试、同集进度和上一次有效线路。
- `testWaitRetryAndResumeSameEpisode` 使用保存在第 14 秒的本地进度，测试等待、重新连接、服务错误和再次尝试。
- `testLargePlaybackFailureKeepsCloseVisible` 使用最大的辅助功能字号，检查竖屏、横屏、滚动和关闭入口。
- `testPreparedBackupSeeksToTheFreezeAndReusesItsLayer` 检查同一集、停顿位置、缓存、静音、画面、历史记录和播放器复用。以原播放器进入等待为起点，直到替换后的画面可见且媒体时间至少前进 0.2 秒。
- `testStaleStandbyRetriesItsExactRoadOnceAheadOfUnprovenSites` 让备用播放器失效，核对重试仍然使用已验证的第二条线路，且不会跨集、重复重试或复用被排除的线路。
- `testLateStandbyFinishesOnlyOneDecoderWithoutStartingMorePages` 给限速视频保留定位时间，确认其他仍在解析的页面已取消。
- `testBriefStallKeepsTheOriginalAndItsPreparedStandby` 在切换确认期内放行原视频，确认没有切错线路，也没有重新打开备用网站。
- `testSeekDuringWarmupKeepsTheRequestAndNeverAdoptsTheOldPoint` 在预备期间拖动，拒绝旧位置与不同时长的剪辑，并验证停用规则后丢弃备用播放器。
- `testStalledPlaybackAutomaticallyReturnsToVideo` 需要先启动 [开发指南中的本机测试服务](../DEVELOPMENT.md#运行含真实系统播放器的测试)。它提供一个独立播放列表，延迟第 3 段的后续字节。播放器应提示等待，在缓冲足够后自动继续。

## 编码与离线

本地容器与音轨验证见 [MKV](Matroska.md)，离线下载与播放流程见[界面记录](Review.md)。系统低延迟超分用独立的[受支持设备测试](SuperResolution.md)，长期播放样片不默认开启超分。

## 系统控制与自动锁屏

- 在“设置 → 播放”关闭“锁屏显示片名和封面”，结束并重新打开应用。播放影片时检查锁屏和控制中心是否只显示 Kazumi、时间与控制。重新开启后检查切集、暂停、换源、重试和关闭时的片名与时间。应用只复用内存中的公开海报。检查项对应 [Now Playing 信息](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter)和[系统请求封面的大小](https://developer.apple.com/documentation/mediaplayer/mpmediaitemartwork/init%28boundssize%3Arequesthandler%3A%29)。
- 按[系统视频播放休眠策略](https://developer.apple.com/documentation/avfoundation/avplayer/preventsdisplaysleepduringvideoplayback)由 AVPlayer 管理播放期间的亮屏。应用不改写全局[自动锁定计时器](https://developer.apple.com/documentation/uikit/uiapplication/isidletimerdisabled)。在真机上检查暂停、出错、定时停止、片尾停留和手动投屏后的自动锁屏。
- [后台播放策略](https://developer.apple.com/documentation/avfoundation/avplayeraudiovisualbackgroundplaybackpolicy)随“后台音频”切换。关闭时，切到后台默认暂停。若开启自动画中画且系统表示可能启动，给它最多两秒完成过渡。已经在画中画、隔空播放或电视播放时，按相应途径继续。开启后台音频时向系统申请尽可能继续播放。
- `RemotePlaybackTests` 只检查发给系统的数据、封面缩放、切换和清除。`PlaybackIntegrationTests` 在实际 AVPlayer 上注入后台和画中画状态。两者都不能代替真机锁屏操作。
