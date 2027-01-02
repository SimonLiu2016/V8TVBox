## Context

小米电视、华为智慧屏和安卓投影仪（及乐播/当贝等投屏 App）均实现 UPnP `AVTransport:1` 服务。我们的 Release 沙盒已具备 `com.apple.security.network.client` 与 `com.apple.security.network.server` 权限。

## Goals / Non-Goals

**Goals:**
- 零第三方原生依赖，纯 Dart 实现 SSDP 发现与 SOAP 控制。
- 同时兼容 `.m3u8` / `.mp4` 在线直链与本机已下载离线影片（经局域网 HTTP 暴露）。
- 投屏开始自动暂停本机声音并同步当前进度；退出投屏自动停止电视端并恢复本机续播。

**Non-Goals:**
- 本次不实现 Apple AirPlay 2 专有协议（macOS 控制中心已自带屏幕镜像）。

## Decisions

1. **双 SSDP 探测**：并发发送 `ST: urn:schemas-upnp-org:service:AVTransport:1` 与 `ST: urn:schemas-upnp-org:device:MediaRenderer:1`，400ms 后重发一次，兼顾不同品牌电视的 SSDP 过滤习惯。
2. **标准 `DIDL-Lite` 元数据**：在 `SetAVTransportURI` 中构造经 XML 转义的 `DIDL-Lite` 片段（含 `<dc:title>` 与正确的 `protocolInfo` MIME 类型），避免华为智慧屏或小米电视因空元数据拒播。
3. **离线视频投屏直通**：通过 `NetworkInterface.list(type: InternetAddressType.IPv4)` 优先选取 `192.168.x.x` / `10.x.x.x` 局域网地址绑定 `HttpServer`，将下载目录内的 `index.m3u8` 及 `.ts`/`.key` 暴露给电视。
