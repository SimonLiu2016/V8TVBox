## Context

V8视听的视频播放运行在独立原生播放窗口（`PlayerWindowApp`），而视频源管理与本地索引采集运行在主窗口。两者共享同一套 `SharedPreferences`（`ConfigService`）与 SQLite 数据库。

## Goals / Non-Goals

**Goals:**
- 播放器窗口播放网络流时，零感知记录 `sourceId` 的起播首帧耗时（EMA 平滑）、播放成功/失败次数与播放中卡顿次数，写入 `ConfigService`（`v8tv.sourceRatings.v1`），避免 SQLite 跨窗口写锁。
- 主窗口打开设置页或刷新评分时调用 `prefs.reload()` 合并最新观影遥测 + `CatalogDb.getPerSourceVideoStats()` + `source_sync_state`，实时算出每个源的 `SourceScore`。
- 人工评级（`pinned` 置顶 + `manualStars` 1–5 星）拥有最高优先级：排序永远优先、展示醒明星标、且在「禁用低分源」时自动受保护。
- 60+ 视频源支持分页（默认 10 条/页）、多维排序与一键治理。

**Non-Goals:**
- 不上报任何遥测数据到外部服务器，全部指标 100% 存储在用户本地。

## Decisions

1. **速度分融合策略**：当某源已有日常观影采集的真实起播耗时（`avgFirstFrameMs > 0`）时，速度分以 **70% 真实起播速度 + 30% 接口响应延迟** 计算（并按播放成功率/卡顿率微调）；尚无观影记录时回退使用接口延迟 `avgLatencyMs`。
2. **样本量平滑**：清晰度分使用贝叶斯平滑 `(hdCount + 2) / (videoCount + 10)`，避免仅采到 1–2 部片的小源虚高拿到 100 分。
3. **跨窗归因准确性**：为 `PlaySource` 新增 `sourceId` 字段并在 `PlayerLaunchPayload` 中序列化，确保在详情页多源聚合后于播放器内切换线路时，遥测数据准确归属到实际播放的那一个源。
