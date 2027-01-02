## Why

自动规则和 AI 批量打标签难免存在漏判的成人内容或不够准确的语义标签，用户需要能够在影片详情页对单部影片的标签进行手工添加、删除、修改以及一键标记/取消成人内容，使归类与儿童保护屏蔽更加精准，且人工修改不应被后续后台采集或 AI 重置覆盖。

## What Changes

- **人工标签持久化与锁定保护（零 Schema 迁移）**：扩展 `videos.ai_tagged = 2` 表示人工编辑锁定；修改按 `normalized_title` 同步覆盖同片所有源记录；后台采集 `upsertVideos`、本地规则回扫、AI 批量打标与「重置标签」均保留人工编辑结果不被覆盖。
- **影片详情页「编辑标签」弹窗与快捷「标记成人」按钮**：
  - 在详情页标签栏提供「编辑标签」按钮，弹窗支持删除已有标签、输入自定义标签（支持逗号分隔批量添加）、点选常用预设标签以及切换「成人 / 限制级内容」开关；
  - 在详情页操作栏提供快捷「标记成人 / 已标成人」按钮，一键切换；
  - 标记为成人内容后若「儿童保护」处于开启状态，立即从首页/分类/搜索结果中屏蔽隐藏并返回上一页提示。

## Capabilities

### New Capabilities
- `v8tv-manual-video-tags`: 单部影片标签人工添加/编辑/删除、一键标记成人内容、人工锁定防覆盖保护及与儿童保护实时联动。

### Modified Capabilities
- （无破坏性修改）

## Impact

- `lib/services/catalog_db.dart`（新增 `updateManualVideoTags`、`getVideoTagState`，并在 `upsertVideos`/`prefilterAdultUntagged`/`applyAiTagResults`/`resetAiTags`/`countTaggingStats` 中支持 `ai_tagged = 2` 锁定保护）
- `lib/state/app_state.dart`（新增 `updateManualVideoTags` 并联动刷新首页、搜索与统计）
- `lib/ui/detail/detail_page.dart`（新增「编辑标签」弹窗、快捷「标记成人」按钮及儿童保护即时屏蔽返回）
