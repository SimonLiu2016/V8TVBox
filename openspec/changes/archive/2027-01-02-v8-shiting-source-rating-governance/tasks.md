## 1. 评分模型、遥测持久化与数据库统计

- [x] 1.1 在 `lib/models/models.dart` 为 `PlaySource` 新增 `sourceId` 字段，并在 `lib/services/player_window_service.dart` 与 `lib/state/app_state.dart` 中透传序列化
- [x] 1.2 新增 `lib/services/source_rating_service.dart`：实现 `SourceManualRating`、`SourcePlaybackTelemetry`、`SourceScore` 及 4 维加权评分算法（含真实起播速度融合、清晰度贝叶斯平滑、人工最高优先级比较器）
- [x] 1.3 在 `lib/services/catalog_db.dart` 新增 `getPerSourceVideoStats()` 聚合每源影片总数与 4K/蓝光/1080P/HD 数量；在 `lib/services/config_service.dart` 持久化人工评级与播放遥测

## 2. 日常观影自动遥测采集

- [x] 2.1 更新 `lib/ui/player/player_page.dart`：在网络播放起播时记录真实首帧耗时、播放成功/失败与缓冲卡顿次数，自动归属到当前线路 `sourceId` 并持久化

## 3. AppState 治理能力与设置页分页排序 UI

- [x] 3.1 更新 `lib/state/app_state.dart`：集成评分快照刷新（含 `prefs.reload()` 同步播放窗口新遥测）、人工星级/置顶设置、一键全部测速、按评分同步优先级、批量禁用低分源
- [x] 3.2 更新 `lib/ui/settings/settings_page.dart`：升级「视频源管理」为多维评分卡片 + 排序/筛选/搜索栏 + 分页器（10/20/50 条）+ 「全部测速」「禁用低分源」「按评分同步优先级」统一功能键

## 4. 测试与本地 Release 发布

- [x] 4.1 补充单元测试（`test/aggregator_playback_test.dart`）：覆盖评分模型、真实播放速度融合、人工最高优先级排序及低分源批量过滤保护逻辑
- [x] 4.2 运行 `openspec validate`、`flutter analyze`、`flutter test` 并执行本地 Release 脚本构建部署 `v1.0.14`
