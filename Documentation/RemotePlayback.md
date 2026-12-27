# 在电视上播放

## AirPlay

在播放器右上角点击 [AirPlay 路由按钮](https://developer.apple.com/documentation/avkit/avroutepickerview)选择设备。系统管理设备发现、连接以及可用路由。能否外播由设备和媒体共同决定，外挂弹幕与手工叠加的字幕可能只在本机显示。要在电视上打开本机文件，优先使用此入口。

## DLNA

1. 电视和手机接入同一个信任的局域网，在电视端开启 DLNA 媒体接收或投屏服务。在设备说明、投屏服务的设置中查找完整的**设备描述网址**，例如 `http://192.168.1.8:8000/device.xml`。端口和路径随设备变化。
2. 在 Kazumi 中先打开可直接访问的 HTTPS 视频。视频就绪后打开“播放选项 → DLNA 投屏”。使用画中画、一起看、AirPlay 外播或本地文件时不显示此项。
3. 填入网址，点“检查设备”。首次访问可能需要允许“本地网络”。确认设备名称和 IP 正确，可选择在本机记住或忘记地址。检查只读取设备描述。
4. 点“开始投屏”，核对视频来源域名和接收端地址后再次确认。电视会收到**包含查询参数的完整视频网址**，可能含有临时授权信息，也可能替换电视上的节目。使用 HTTP 时局域网内的传输未经加密。只在你信任的网络和接收端上使用。
5. 电视直接读取视频。控制页提供暂停、播放、前后跳转与拖动。电视确认过的视频时间会用于回到本机。本机的定时暂停在连上后取消，后台不轮询，重新打开应用后再检查进度。电视上的播放不需要手机保持亮屏。

| 返回方式 | 电视 | 本机 |
| --- | --- | --- |
| 停止投屏并在本机续播 | 确认停止 | 回到最近位置并播放 |
| 停止投屏 | 确认停止 | 回到最近位置并暂停 |
| 仅断开控制 | 不发送停止，可能继续播放 | 回到最近位置并暂停 |

### 常见问题

- 电视只列出名称，找不到设备描述网址时，可以尝试 AirPlay。按 [Apple 本地网络说明](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)，iOS 上的 SSDP 组播发现需要特定的签名权限，本工程没有启用该权限，也不扫描网段。
- 连接失败时请检查本地网络权限、访客网络隔离和电视设置。当前仅接受私有 IPv4 或 IPv6 ULA 地址，设备描述和控制服务需要相同协议、IP 和端口。拒绝用户信息、查询参数和跳转。系统 [ATS 例外](https://developer.apple.com/documentation/BundleResources/Information-Property-List/NSAppTransportSecurity/NSExceptionDomains)限定到这四个私有地址段。未关闭互联网传输保护。
- 开始播放后没有画面，可改用 AirPlay 或本机播放。电视需要支持该容器、编码、TLS 或分段协议。接收端没有应用里的 Cookie、专用请求头、外挂字幕、弹幕、超分和播放倍速。链接过期后需要重新打开。每次投屏限当前一集。
- 接收端不支持跳转时可能从头播放。如果电视未返回当前视频的地址，暂停控制，允许重新检查或仅断开。检测到电视切换了播放内容时，自动断开，不再发送控制指令。设备响应和操作之间仍存在网络时差。
- 对异常 XML、超过 512 KiB 的响应、跨来源控制、凭据、服务名和 SOAP 错误状态均做检查。协议依据 [UPnP Device Architecture](https://openconnectivity.org/upnp-specs/UPnP-arch-DeviceArchitecture-v2.0-20200417.pdf) 和 [AVTransport](https://openconnectivity.org/wp-content/uploads/2015/11/UPnP-av-AVTransport-Service.pdf)，当前使用 InstanceID 0、REL_TIME 和 1 倍速。

## 验证范围

先准备[开发指南中的本机测试服务](../DEVELOPMENT.md#运行含真实系统播放器的测试)，再运行 `KazumiTests/RendererIntegrationTests` 与 `KazumiUITests/RendererUITests`。服务提供设备描述，并响应设置网址、播放、暂停、定位、读状态、读进度、停止和错误请求。测试中使用的地址是模拟器 Debug 专用回环端点，媒体网址为保留的示例域名。测试服务不会转发、连接视频源或播放音视频。模拟器中真正解码的是项目自制无声短片。

这些验证覆盖控制端、协议行为和本机恢复。AirPlay 外播、实体电视格式兼容性与局域网权限提示需要实际设备。
