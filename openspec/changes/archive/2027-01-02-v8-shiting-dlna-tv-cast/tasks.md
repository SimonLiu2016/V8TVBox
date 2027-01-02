## 1. DLNA/UPnP 投屏引擎与局域网离线媒体服务

- [x] 1.1 新增 `lib/services/dlna_cast_service.dart`：实现双 SSDP 设备发现、设备 XML 解析、SOAP `AVTransport:1` 控制（`SetAVTransportURI`+`DIDL-Lite`、`Play`、`Pause`、`Stop`、`Seek`、`GetPositionInfo`）与本地离线片 `LocalLanMediaServer`
- [x] 1.2 更新 `macos/Runner/Info.plist`：补充 `NSLocalNetworkUsageDescription` 中文权限说明

## 2. 播放器窗口投屏按钮、设备选择与遥控面板

- [x] 2.1 更新 `lib/ui/player/player_page.dart`：在控制栏新增「投屏」按钮与设备选择弹窗；投屏时暂停本机播放、同步进度并切换为遥控面板（暂停/继续、快退/快进 15s、进度拖拽、切集联投、退出投屏恢复本机播放）

## 3. 测试与本地 Release 发布

- [x] 3.1 补充单元测试（`test/aggregator_playback_test.dart`）：覆盖 DLNA 设备 XML 解析、`DIDL-Lite` 元数据转义构造与 `HH:MM:SS` 时间格式编解码
- [x] 3.2 运行 `openspec validate`、`flutter test` 并执行本地 Release 脚本构建部署 `v1.0.21`
