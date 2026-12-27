# Windows 0.6.1 预览版

[下载 x64 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v0.6.1/Kazumi-0.6.1-win-x64.zip) · [校验值](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v0.6.1/Kazumi-0.6.1-win-x64.zip.sha256) · [版本说明](https://github.com/styxyyc/Kazumi-Native/releases/tag/windows-v0.6.1)

Windows 10 / 11 x64。使用 PowerShell 运行 `Get-FileHash .\Kazumi-0.6.1-win-x64.zip` 并比对 SHA-256。完整解压后启动 Kazumi.exe。包内包含 .NET 与 libVLC。未签名，未验证 ARM64。移除程序前请备份媒体库，删除程序目录不会清理独立用户数据。

## 从追番到续播

1. 从首页或搜索打开详情，点「追番」。在媒体库按观看状态筛选，或新建片单。
2. 拖入视频或单季文件夹，确认集号和字幕。目录海报来自 Bangumi，播放需自行提供有权使用的视频。
3. 通过进度条定位，用字幕菜单选择音轨、内嵌字幕或外挂字幕。按 F 切换全屏，按 P 置顶，按空格暂停。
4. 从首页继续观看。备份和 WebDAV 同步需要单独配置，不会自动在所有平台间传递进度。

[首页与片库](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/LIBRARY.md) · [播放指南](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/PLAYER.md) · [更新](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/UPDATES.md) · [源码](https://github.com/styxyyc/Kazumi-Native/tree/windows)

[查看笔记本示意图](Brand/WindowsDevice.svg) · [离线图册](Preview.html#Windows-Home)

截图来自 Windows 10 x64、150% 缩放的 WPF 客户端。浅色首页、详情和媒体库来自隔离数据目录的 Release 构建，深色首页沿用 0.6.1 分支实拍。播放器使用 [ITEC 视频轨](https://ftp.itec.aau.at/datasets/DASHDataset2014/BigBuckBunny/4sec/bunny_2409742bps/)的无声节选，[Big Buck Bunny](https://peach.blender.org/about/) © 2008 Blender Foundation，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。设备外框仅供排版。
