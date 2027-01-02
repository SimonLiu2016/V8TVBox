## Context

SQLite `videos` 表已有 `ai_tags`（逗号分隔）、`is_adult`（0/1）与 `ai_tagged`（此前为 0 未标 / 1 已标）。本变更无需升级数据库版本即可通过 `ai_tagged = 2` 实现人工编辑锁定。

## Goals / Non-Goals

**Goals:**
- 用户在详情页可随时增删改任意影片的标签，并显式设置 `is_adult = true/false`。
- 人工修改跨源同步（按 `normalized_title`），且被采集器、本地回扫、AI 批量打标与「重置标签」永久保护。
- 在「儿童保护」开启时将某片标记为成人内容，立即触发屏蔽并刷新界面。

**Non-Goals:**
- 不做标签云批量重命名工具（聚焦单部影片详情页的精准人工修正）。

## Decisions

1. **三态 `ai_tagged`**：`0` 未标注、`1` 自动/AI 标注、`2` 人工锁定。`upsertVideos` 中使用 `CASE WHEN videos.ai_tagged = 2 THEN videos.is_adult ELSE MAX(videos.is_adult, excluded.is_adult) END`，既防止误标被覆盖，也允许人工将误判影片纠偏为非成人。
2. **标签解析归一化**：新增工具函数 `normalizeManualTagList`（支持中英文逗号/空格拆分、去重、去 `#` 前缀），保证标签整洁一致。
