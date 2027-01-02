## 1. 清理官采源与官采线路过滤

- [x] 1.1 从 `sources.json` 移除纯官采源 `jianan`（建安）
- [x] 1.2 在 `lib/models/models.dart` 与 `lib/data/maccms_client.dart` 中实现官采网页链接识别、自动过滤纯官采线路及 `.m3u8`/`.mp4` 直链线路置顶排序

## 2. 详情页多源并发线路聚合

- [x] 2.1 在 `lib/services/catalog_db.dart` 新增 `findSourceRefsByTitle(String title)` 查询同片在本地索引中的全部 `(sourceId, vodId)`
- [x] 2.2 在 `lib/state/app_state.dart` 新增 `fetchAggregatedDetail(VideoItem item)` 并发拉取最多 6 个已启用源的详情并合并去重可播线路（附带源名、直链置顶、单源失败容错）
- [x] 2.3 更新 `lib/ui/detail/detail_page.dart` 使用 `fetchAggregatedDetail`

## 3. 测试与本地 Release 构建

- [x] 3.1 补充单元测试（`test/aggregator_playback_test.dart`）覆盖官采网页过滤与直链优先排序
- [x] 3.2 运行 `openspec validate`、`flutter analyze`、`flutter test` 并执行本地 Release 脚本构建部署 `v1.0.13`
