## 1. 数据模型与 SQLite 聚合检索

- [x] 1.1 扩展 `lib/models/models.dart` 中 `SearchFilter` 新增 `aiTag` 字段，并在 `matches` 中支持 `aiTag` 过滤及 `genre` 同时匹配 `type_name` 与 `aiTags`
- [x] 1.2 扩展 `lib/services/catalog_db.dart`：新增 `topAiTags({bool excludeAdult, int limit})` 按去重片名聚合高频标签；更新 `searchLocal` 支持 `filter.aiTag` 过滤及 `filter.genre` 同时匹配 `type_name` 与 `ai_tags`

## 2. UI 联动（搜索页、详情页、设置页）

- [x] 2.1 更新 `lib/ui/category/search_page.dart`：新增动态「AI 标签」筛选行（含数量、随儿童保护自动刷新）、支持 `initialAiTag` 与 `standalone` 独立返回栏模式
- [x] 2.2 更新 `lib/ui/detail/detail_page.dart`：将 `# 标签` 徽章改为可点击按钮，点击后推入 `SearchPage(initialAiTag: tag, standalone: true)`
- [x] 2.3 更新 `lib/ui/settings/settings_page.dart`：在「视频标签管理」卡片新增「查看标签分布」按钮与弹窗，展示 Top 60 标签统计并支持点击任意标签直达搜索

## 3. 测试与本地 Release 发布

- [x] 3.1 补充单元测试（`test/aggregator_playback_test.dart`）：覆盖 `SearchFilter.aiTag` 匹配、`genre` 命中 `aiTags` 与 `aggregateAiTagCounts` 去重计数排序
- [x] 3.2 运行 `openspec validate`、`flutter analyze`、`flutter test` 并执行本地 Release 脚本构建部署 `v1.0.12`
