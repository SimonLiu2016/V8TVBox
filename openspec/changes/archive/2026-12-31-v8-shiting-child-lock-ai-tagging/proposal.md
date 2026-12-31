## Why

作为家庭桌面观影软件，采集站片库中混杂有伦理、成人、福利等限制级内容，当前缺乏默认的「儿童保护」过滤机制，容易在首页、分类或搜索中被意外展示；同时单靠采集站原始 `type_name` 难以识别伪装在普通分类中的成人内容，也缺少语义标签辅助检索。需要引入默认开启的「儿童保护」开关、入库实时成人标注，以及可配置的 AI 批量视频打标签能力。

## What Changes

- **默认开启「儿童保护」开关与全链路过滤**：
  - 设置页新增「儿童保护」开关（默认 `true`），关闭时弹出二次确认提示（支持可选 4 位 PIN 码锁定，防误关）。
  - 开启时，首页（Hero + 全部横向 Rail）、分类浏览页、本地索引搜索与远程流式搜索均强制过滤所有 `is_adult = 1` 的成人内容，且搜索页自动隐藏「伦理」「成人」题材标签。
- **本地索引实时成人标注与 SQLite v3 无损升级**：
  - `CatalogDb` 升级至 SQLite v3（自动 `ALTER TABLE` 无损迁移），新增 `is_adult`、`ai_tags`、`ai_tagged` 三列及索引。
  - 实现本地确定性规则引擎 `AdultContentClassifier`，在 `upsertVideos()` 写入本地索引时实时标注 `is_adult`，并在数据库升级后自动对存量影片执行一次规则回扫。
- **设置页「AI 给视频打标签」能力**：
  - 新增 `AiTaggingService`，基于标准 OpenAI 兼容 `/v1/chat/completions` 协议（支持 Ollama 本地 / DeepSeek / OpenAI / 通义千问 / 自定义端点，自动复用 macOS 系统代理感知）。
  - 每批打包 25 部影片纯文本摘要发起一次结构化 JSON 请求，批量返回 `is_adult`（二次精准识别成人内容）与语义标签 `tags`（写入 `ai_tags` 并参与本地搜索与详情页展示）。
  - 设置页新增「AI 视频打标签」配置与任务卡片：提供 Ollama / DeepSeek / OpenAI 快捷预设、Base URL / API Key / Model 配置、测试连接、一键批量打标签（含实时进度与暂停/恢复）、空闲自动打标开关及重置标注状态。

## Capabilities

### New Capabilities

- `v8tv-child-protection`: 默认开启的儿童保护开关（含二次确认/可选 PIN 码）、入库实时规则标注与首页/分类/搜索全链路成人内容强制过滤。
- `v8tv-ai-tagging`: OpenAI 兼容协议的 AI 批量视频打标签与成人二次识别服务，及设置页配置与任务进度管理。

### Modified Capabilities

<!-- 以独立新能力扩展，不破坏既有主规格 -->

## Impact

- **数据与模型**：`lib/models/models.dart`（`VideoItem` 增加 `isAdult`、`aiTags`）、`lib/services/catalog_db.dart`（v2 → v3 无损迁移 + `excludeAdult` 过滤 + `ai_tags` 搜索）。
- **新增服务**：`lib/services/adult_classifier.dart`、`lib/services/ai_tagging_service.dart`。
- **状态与 UI**：`lib/services/config_service.dart`、`lib/state/app_state.dart`、`lib/ui/settings/settings_page.dart`、`lib/ui/category/search_page.dart`、`lib/ui/category/category_page.dart`、`lib/ui/detail/detail_page.dart`。
