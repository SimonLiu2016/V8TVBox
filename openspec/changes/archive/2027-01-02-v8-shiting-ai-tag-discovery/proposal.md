## Why

本地索引库已通过 AI 批量打标沉淀出上千个语义标签（如悬疑、甜宠、逆袭、限制级等），但当前这些标签仅在影片详情页以静态徽章展示，搜索页无法直接浏览和点选 AI 标签，「题材」筛选也未命中 `ai_tags`，导致标签价值未能释放，用户也难以直观感知和按标签找片。

## What Changes

- **搜索页新增「AI 标签」筛选行**：从本地 SQLite 动态聚合高频 AI 语义标签（含计数），支持一键点选筛选；随「儿童保护」开关自动联动（开启时隐藏限制级/成人影片标签，关闭后自动展示）。
- **「题材」筛选同步匹配 `ai_tags`**：扩展 `CatalogDb.searchLocal` 与 `SearchFilter.matches`，使题材芯片同时命中 `type_name` 与 `ai_tags`。
- **详情页 `# 标签` 支持点击找同款**：点击详情页任意 AI 标签徽章，直接打开搜索页并按该标签筛出同类影片。
- **设置页「视频标签管理」新增「查看标签分布」**：以弹窗展示全库 Top 60 高频标签及对应影片数，点击任意标签即可直达搜索结果。

## Capabilities

### New Capabilities
- `v8tv-ai-tag-discovery`: AI 语义标签的聚合展示、多维联合检索、详情页标签点击找同款与标签分布视图。

### Modified Capabilities
- （无破坏性修改，纯增强型体验扩展）

## Impact

- `lib/models/models.dart`（`SearchFilter` 新增 `aiTag` 字段）
- `lib/services/catalog_db.dart`（`topAiTags` 聚合查询、`searchLocal` 接入 `aiTag` 与 `genre` 匹配 `ai_tags`）
- `lib/ui/category/search_page.dart`（动态 AI 热门标签行、支持 `initialAiTag` 路由入参）
- `lib/ui/detail/detail_page.dart`（`# 标签` 可点击跳转）
- `lib/ui/settings/settings_page.dart`（视频标签管理新增「查看标签分布」弹窗）
