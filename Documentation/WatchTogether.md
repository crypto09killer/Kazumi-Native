# 同步观看

## 使用方式

1. 两位观众在自己的设备上打开相同版本的同一集。两端视频需可播放并提供完整时长。
2. 打开播放选项，进入“一起看”。先加入的人可以直接使用随机房间名和昵称。默认地址采用 [Syncplay 官方公布的公共服务器](https://syncplay.pl/download/) 中的 `syncplay.pl:8996`。也可展开“服务器”，填写可信的免密码 Syncplay 服务器。
3. 核对提示后点“加入房间”。只有点按后才发起连接。使用“分享房间信息”把服务器和房间名交给另一方，双方都需要点击加入。无需把视频发给对方。
4. 第一位观众保留本机进度并暂停等待。后加入者跟随房间时钟。两端均可操作播放、暂停、拖动与前后跳转。主控栏左下方的双人图标可查看成员、最近操作、延迟或退出。
5. 断线后由用户选择是否重新加入。同步期间使用 1 倍速，暂停自动连播。结束、切换视频、进入后台、外放设备断开、系统中断或定时暂停时离开房间，恢复原来的速度。

## 数据和连接

- 使用 Apple [Network.framework 的协议适配器](https://developer.apple.com/documentation/network/nwprotocolframer/instance/prependapplicationprotocol%28options%3A%29) 完成 STARTTLS，接着使用 [NWProtocolTLS.Options](https://developer.apple.com/documentation/network/nwprotocoltls/options)。握手前只发送加密协商请求。拒绝升级、未通过系统证书验证、房间不符或超时即中止。
- 协议参考 [Syncplay 消息定义](https://github.com/Syncplay/syncplay/blob/master/syncplay/protocols.py)与[服务端行为](https://github.com/Syncplay/syncplay/blob/master/syncplay/server.py)。房间和用户列表可能公开。服务器能看到网络地址，服务器和其他参与者可能看到房间、昵称、视频时长及播放位置。媒体描述固定为 video、大小 0，保留时长。不会发送片名、封面、文件路径、网址、字幕、弹幕或账号凭据。
- 只接受当前视频的播放状态和位置。忽略聊天、远端播放列表、网址及打开文件的指令。没有自动切换片源。时长、时间戳和消息大小有上限。等待本机操作的确认时忽略过期状态，进度条拖动结束后再发送最终位置。按估计的单程延迟校正播放时间。
- 如果双方使用不同剪辑、不同片头或存在动态广告，画面仍可能错位。当前不提供账号、密码房间、聊天、受控房间管理、共享播放列表、SharePlay 或后台同步。

## 本机验证

启动仓库内的 `Scripts/OfflineFixture.py`，用 Xcode 在模拟器运行 `KazumiTests/SyncplayIntegrationTests`。测试服务监听回环地址 18376 和 18377。临时生成的密钥文件在加载后删除。临时 CA 仅由 XCTest 中的验证逻辑用于本次本机服务器连接，限定 127.0.0.1、服务证书用途及[指定的信任锚](https://developer.apple.com/documentation/security/sectrustsetanchorcertificatesonly%28_%3A_%3A%29)，不安装系统证书。真实应用使用系统默认信任。负向测试应能在日志中看到证书拒绝。

两路播放器使用项目内自制的无声样片，各自拥有播放引擎和加密连接。此测试不连接公共房间，也不表示跨设备网络延迟和第三方服务可用性已验证。
