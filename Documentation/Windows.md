# Windows 1.0.5 预发行版

[下载 x64 安装包](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.msi) · [MSI 校验值](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.msi.sha256) · [便携 ZIP](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.zip) · [ZIP 校验值](https://github.com/styxyyc/Kazumi-Native/releases/download/windows-v1.0.5/Kazumi-1.0.5-win-x64.zip.sha256) · [预发行说明](https://github.com/styxyyc/Kazumi-Native/releases/tag/windows-v1.0.5)

## 安装与更新

适用于 Windows 10 1809 及以上和 Windows 11 x64。两个发行包内都包含 .NET 和 LibVLC，任选一个即可。当前预发行版未签名，尚无 ARM64 原生包。下载后在 PowerShell 中运行相应命令，与上方对应的 SHA-256 文件比对。

```powershell
Get-FileHash .\Kazumi-1.0.5-win-x64.msi -Algorithm SHA256
Get-FileHash .\Kazumi-1.0.5-win-x64.zip -Algorithm SHA256
```

- **安装版**　双击 MSI，输入安装路径，或点「浏览…」选择本地空文件夹。可恢复默认目录 `%LOCALAPPDATA%\Programs\Kazumi Native`，安装完成后可直接打开 Kazumi。
- **便携版**　完整解压 ZIP 到独立可写目录，运行 `Kazumi.exe`。保留全部程序文件。要移除时，退出后删除该程序目录。
- **更新**　在应用「设置 → 软件更新」保留「包含 Windows 预发行版」，点击「检查更新」。安装版下载 MSI，便携版下载 ZIP。便携版改用安装版时，请先退出，直接运行 MSI。

更新和修复会沿用原来的安装位置。若想换盘，请退出 Kazumi，在 Windows「设置 → 应用」中卸载 Kazumi Native，再重新运行 MSI 选择目录。在应用「设置 → 软件更新」可以打开当前程序目录。

[查看安装向导和路径说明](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/UPDATES.md)

两种方式使用同一个用户数据目录 `%LOCALAPPDATA%\Kazumi.Native`，卸载程序会保留其中的媒体库和视频。更新前可退出并备份该目录。媒体库副本和未完成的 Windows 后台下载需要 0.9.0 或更新的客户端。

## 首页与设置

- 鼠标停在海报上时可以直接上下滚动整页。Shift + 滚轮或横向滚轮可左右浏览片架。
- 点击左下角「设置」或按 Ctrl + 逗号，在主窗口调整偏好。按 Esc、Alt + ← 或点返回箭头会先关闭弹窗，再逐层返回原来的页面。折叠侧栏和后台检查更新不会清空当前的代理或 WebDAV 表单。
- 角色与配音头像从顶部取景。首页优先加载大图和视野附近的海报。拖动窗口边缘时保留当前播放画面。
- 主窗口标志按 32 个逻辑像素显示。任务栏、开始菜单、播放器和安装向导保留原图的播放键、渐变与 K 形阴影，去掉白色底板。[查看原图与透明版对照](https://github.com/styxyyc/Kazumi-Native/blob/windows-v1.0.5/docs/screenshots/windows-taskbar.png)
- 主窗口、播放器和安装向导使用系统阴影。Windows 10 在普通窗口边缘加了一条细线，最大化和全屏时隐藏。

[查看设置与返回操作](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/LIBRARY.md#设置与返回)

## 播放与声音

点击播放后，应用会从已启用的规则中匹配片名和集号，先解出画面的一路先播。已手动指定的来源和本地视频优先保留。点击「切换来源」后，列表会保留当前线路，并逐一显示试播成功的备选、画面尺寸和等待时间。打开列表不会中断当前播放。

在「更多 → 画面与画质」查看能确认的实际分辨率和放大倍数。多档视频可选「自动」「优先最高画质」或画质上限。切换时尽量保留进度、暂停与手动静音状态。单档视频如果只有 1080 × 608，画面高度只有 608 像素，建议换到更清晰的来源。

[查看切换来源菜单](https://github.com/styxyyc/Kazumi-Native/blob/windows-v1.0.5/docs/screenshots/windows-source-switch.png) · [查看画质菜单](https://github.com/styxyyc/Kazumi-Native/blob/windows-v1.0.5/docs/screenshots/windows-source-quality.png)

旧版可能在退出播放器后留下 Windows 应用静音。看到提示后，点击播放器底部的扬声器或按 M，只恢复 Kazumi 的声音。若仍然无声，检查 Windows 音量合成器中的输出设备、应用音量和播放器的「字幕与音轨」。

## 直连规则与网络

1. 在「设置 → 视频源规则 → 直连规则」查看来源站点。选择 guangsu、mdzy、lzizy 中需要的规则，或点「安装并启用 3 条」。无需先连接 GitHub。已有同名项会保留，停用状态不会被批量安装改变。
2. 要选其他规则，打开「规则仓库」搜索。核对目标域名后点「安装并启用」。在「管理规则」里可以停用、排序或移除。启用后会向对应站点发送公开片名或你确认的搜索词，请只访问有权使用的内容。
3. 自动匹配失败时，点「切换来源 → 更多来源」，展开规则后点击片名。必要时可手动对应集号，部分站点还需在临时窗口完成验证。并行试播会使用额外流量，可在「设置 → 视频源规则」关闭「优先播放最先出画的来源」。卡顿时自动换源单独控制，默认关闭。
4. 「设置 → 代理与图片」可以分别控制公开资料备用线路和图片加速。1.0.2 未设置应用内代理的用户首次升级后，图片「原站」值会改为「自动」。如只使用原站，请关闭「自动切换公开线路」并把「图片加速」调回「原站」。

[14 条官方索引规则的检查记录](https://github.com/styxyyc/Kazumi-Native/blob/windows-v1.0.5/docs/RULE-COMPATIBILITY.md) · [查看规则来源与界面](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/SOURCES.md) · [网络与缓存说明](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/ADVANCED.md)

## 从追番到续播

1. 从首页或搜索打开详情，点「追番」。在媒体库按观看状态筛选，或新建片单。
2. 拖入视频或单季文件夹，确认集号和字幕。目录海报来自 Bangumi，播放需自行提供有权使用的视频。
3. 通过进度条定位，用字幕菜单选择音轨、内嵌字幕或外挂字幕。按 F 切换全屏，按 P 置顶，按空格暂停。
4. 从首页继续观看。备份和 WebDAV 同步需要单独配置，不会自动在所有平台间传递进度。

[首页与片库](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/LIBRARY.md) · [播放指南](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/PLAYER.md) · [更新](https://github.com/styxyyc/Kazumi-Native/blob/windows/docs/UPDATES.md) · [源码](https://github.com/styxyyc/Kazumi-Native/tree/windows)

[查看笔记本示意图](Brand/WindowsDevice.svg) · [离线图册](Preview.html#Windows-Home)

截图来自 Windows 10 x64、150% 缩放的 WPF 客户端。浅色首页、详情和媒体库来自隔离数据目录的 Release 构建，深色首页沿用 0.6.1 分支实拍。播放器使用 [ITEC 视频轨](https://ftp.itec.aau.at/datasets/DASHDataset2014/BigBuckBunny/4sec/bunny_2409742bps/)的无声节选，[Big Buck Bunny](https://peach.blender.org/about/) © 2008 Blender Foundation，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。设备外框仅供排版。
