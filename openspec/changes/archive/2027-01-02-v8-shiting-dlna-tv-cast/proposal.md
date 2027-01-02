## Why

家庭客厅常见的小米电视、华为智慧屏与安卓投影仪均原生支持 DLNA / UPnP 协议。在 Mac 上通过 V8视听 找到心仪影片后，用户希望直接在播放器窗口内一键将视频投屏到大屏电视观看，并支持远程暂停/进度/切集控制与离线已下载影片投屏。

## What Changes

- **纯 Dart 原生 DLNA / UPnP 投屏引擎**：新增 `DlnaCastService`，通过 UDP SSDP 双查询（`AVTransport:1` + `MediaRenderer:1`）发现局域网内全部智能电视与投影仪，拉取设备 XML 解析 `friendlyName` 与 `AVTransport` 控制地址，通过 SOAP 下发 `SetAVTransportURI`（携带标准 `DIDL-Lite` 元数据兼容小米/华为电视）、`Play`、`Pause`、`Stop`、`Seek` 与 `GetPositionInfo`。
- **本地已下载离线片局域网投屏**：新增轻量 `LocalLanMediaServer`，当投屏已下载到本地的离线影片时，自动检测 Mac 局域网 IPv4 地址并启动临时 HTTP 媒体服务将离线 `.m3u8`/`.ts`/`.mp4` 推送给电视。
- **macOS 本地网络权限声明**：在 `macos/Runner/Info.plist` 增加 `NSLocalNetworkUsageDescription`，确保 macOS 15+ 弹出清晰中文授权提示。
- **播放器窗口投屏按钮与遥控面板**：在播放器控制栏增加「投屏」按钮与设备选择弹窗；投屏后自动暂停 Mac 本机声音并同步播放进度，窗口切换为投屏遥控界面（暂停/继续、快进/快退 15s、进度拖拽、切集、退出投屏恢复本机播放）。

## Capabilities

### New Capabilities
- `v8tv-dlna-tv-cast`: 局域网 DLNA/UPnP 电视投屏发现、在线与离线媒体推流、电视遥控与进度同步。

### Modified Capabilities
- （无破坏性修改）

## Impact

- `lib/services/dlna_cast_service.dart`（新增：SSDP 设备发现、XML 解析、SOAP AVTransport 控制、DIDL-Lite 构造与局域网离线媒体 HTTP 服务）
- `lib/ui/player/player_page.dart`（新增投屏按钮、设备选择弹窗、投屏遥控覆盖层、进度同步与切集联投）
- `macos/Runner/Info.plist`（新增 `NSLocalNetworkUsageDescription`）
