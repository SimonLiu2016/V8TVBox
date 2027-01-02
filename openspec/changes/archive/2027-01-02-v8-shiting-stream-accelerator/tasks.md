## 1. libmpv 大缓冲与断流重连 + 本机 HLS 并发预取代理

- [x] 1.1 更新 `lib/services/playback.dart`：在 `PlayerController` 中配置 `128MB` 缓冲、`cache-secs=120`、`demuxer-max-bytes=150MiB`、`demuxer-max-back-bytes=50MiB` 与 FFmpeg HTTP 自动重连参数
- [x] 1.2 新增 `lib/services/hls_proxy_service.dart`：实现本机 `127.0.0.1` 并发 HLS 预取代理（Master Playlist 自动选最高码率、分片/密钥地址重写、5 并发 Lookahead 6 片预拉、单片重试 2 次、96MB 内存 LRU 缓存、下一集 `prefetchUrl` 与关窗资源释放）

## 2. 播放器自动切源与下一集智能预热

- [x] 2.1 更新 `lib/ui/player/player_page.dart`：接入 `HlsProxyService` 加速远程 `.m3u8` 播放；新增 12 秒起播看门狗与报错自动切源（Auto-Failover）；进度 >80% 自动预热下一集前 3 分片

## 3. 测试与本地 Release 构建

- [x] 3.1 补充单元测试（`test/aggregator_playback_test.dart`）：覆盖 HLS 代理播放列表重写（含 AES-128 密钥与相对路径解析）与本地环回代理端到端并发分片服务
- [x] 3.2 运行 `openspec validate`、`flutter analyze`、`flutter test` 并执行本地 Release 脚本构建部署 `v1.0.15`
