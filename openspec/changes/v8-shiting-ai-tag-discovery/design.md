## Context

本地 SQLite `videos.ai_tags` 以逗号分隔存储去重影片的语义标签（例如 `硬核科幻,悬疑烧脑` 或 `成人,限制级,伦理`）。需要一种轻量、零 Schema 变更的方式将其接入搜索筛选、详情页导航与设置页统计视图，同时严格遵守「儿童保护」开关约束。

## Goals / Non-Goals

**Goals:**
- `CatalogDb.topAiTags(excludeAdult, limit)` 在内存中按去重片名聚合高频标签，响应 < 30ms。
- `SearchFilter` 新增 `aiTag` 维度，与频道/题材/地区/年份/状态/评分自由组合。
- `SearchPage` 支持独立推入模式（`initialAiTag` + 顶部返回条），方便从详情页或标签分布弹窗直达。
- 儿童保护开启时，`topAiTags`、`searchLocal` 与详情页跳转全链路不泄露成人/限制级标签与影片。

**Non-Goals:**
- 不改变 SQLite 表结构（复用已有 `ai_tags` 与 `is_adult` 列）。
- 不为远程直查模式提供 `topAiTags`（AI 标签为本地索引独有能力）。

## Decisions

1. **去重聚合策略**：SQL 执行 `SELECT normalized_title, MAX(ai_tags) AS tags FROM videos WHERE ai_tags != '' [AND is_adult = 0] GROUP BY normalized_title`，在 Dart 侧拆分逗号并计数排序取 Top N，避免同一影片多源重复计数。
2. **题材兼容 AI 标签**：`SearchFilter.matches` 与 `CatalogDb.searchLocal` 中 `genre` 维度同时匹配 `type_name` 和 `ai_tags`，不破坏已有筛选行为且扩大召回。
3. **详情页 / 设置页直达搜索**：`SearchPage(initialAiTag: tag, standalone: true)` 在推入路由时自带顶部返回栏与 `Esc` 返回支持，退出后无缝回到原页面。
