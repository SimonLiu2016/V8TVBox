## Why

第三方采集视频源普遍存在单连接限速、节点网络抖动、偶发 5xx/断流等问题，而现有 `PlayerController` 使用默认 `libmpv` 配置（小缓冲、无断流重连、单线程串行拉取 `.ts` 分片），遇到慢源或抖动时极易转圈卡顿甚至中断播放。

## What Changes

- **第 1 层：`libmpv` 大内存缓冲与断流自动重连**：配置 `128MB` 缓冲、`cache-secs=120`、`demuxer-max-bytes=150MiB`、`demuxer-max-back-bytes=50MiB` 与 FFmpeg HTTP 自动重连参数（`reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=5`）。
- **第 2 层：本机 `127.0.0.1` HLS 并发预取代理**：新增 `HlsProxyService`，对 `.m3u8` 流自动重写分片与密钥地址到本地环回代理，采用 **5 并发提前预拉后续 6 个 `.ts` 分片 + 单片自动重试 2 次 + 96MB 内存 LRU 缓存**，突破单连接限速，关窗自动释放不占磁盘；若拉取/解析失败自动透明降级回原始直链。
- **第 3 层：起播超时/失败自动切源（Auto-Failover）**：在播放页设置 12 秒起播看门狗，遇解析失败、解码报错或 12 秒未出首帧时自动记录失败遥测并无缝切换到下一个未尝试的可用直链线路续播。
- **第 4 层：下一集智能预热**：当前剧集播放进度超过 80% 时，后台静默解析下一集 `.m3u8` 并预拉前 3 个分片进代理缓存，实现切集秒播。

## Capabilities

### New Capabilities
- `v8tv-stream-accelerator`: 第三方视频流 4 层加速与抗卡顿体系（libmpv 大缓冲重连、本机 HLS 并发预取代理、自动切源故障转移与下一集智能预热）。

### Modified Capabilities
- （无破坏性修改）

## Impact

- `lib/services/playback.dart`（`PlayerController` 底层 `libmpv` 缓冲与重连参数调优）
- `lib/services/hls_proxy_service.dart`（新增：本机 `127.0.0.1` HLS 并发预取代理与内存 LRU 缓存）
- `lib/ui/player/player_page.dart`（接入代理加速、12s 起播超时/报错自动切源、>80% 下一集预热）
