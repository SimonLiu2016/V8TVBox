## 1. 数据库人工标签持久化与锁定保护

- [x] 1.1 更新 `lib/services/catalog_db.dart`：新增 `updateManualVideoTags`、`getVideoTagState` 与 `normalizeManualTagList`；在 `upsertVideos`、`prefilterAdultUntagged`、`applyAiTagResults`、`countTaggingStats`、`resetAiTags` 中全面保护 `ai_tagged = 2` 人工锁定记录

## 2. 状态联动与详情页编辑 UI

- [x] 2.1 更新 `lib/state/app_state.dart`：新增 `updateManualVideoTags`，保存后实时刷新统计、首页与搜索过滤结果
- [x] 2.2 更新 `lib/ui/detail/detail_page.dart`：加载最新标签与成人状态，新增「编辑标签」弹窗（删/增/预设/成人开关）及快捷「标记成人」按钮

## 3. 测试与本地 Release 构建

- [x] 3.1 补充单元测试（`test/aggregator_playback_test.dart`）：覆盖 `normalizeManualTagList` 拆分去重清洗
- [x] 3.2 运行 `openspec validate`、`flutter test` 并执行本地 Release 脚本构建部署 `v1.0.18`
