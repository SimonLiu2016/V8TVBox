## Context

基于已归档发布的 `v1.0.7+9`（本地 SQLite v2 索引、6 维搜索、外置 `sources.json`、系统代理感知）。现需增加默认开启的「儿童保护」、本地索引成人标注及 AI 批量打标签能力（动机见 `proposal.md`）。

## Goals / Non-Goals

**Goals:**
- 儿童保护默认开启，从 SQL 查询层到远程流式聚合层 100% 过滤成人内容，零漏网。
- SQLite v2 → v3 无损升级并自动对存量影片执行一次本地规则回扫标注。
- AI 打标签支持所有 OpenAI 兼容协议（含免费离线的本机 Ollama 与主流云端模型），批量打包降低 Token 消耗与请求次数。

**Non-Goals:**
- 不在客户端内置硬编码云端 API Key（由用户自行在设置页填入 Key 或连接本机 Ollama）。
- 不把视频画面/图片发给视觉大模型（仅用纯文本片名/类型/地区/年份/备注/主演做高速低成本文本分类）。

## Decisions

### Decision 1: 两级成人标注引擎 (`AdultContentClassifier` + `AiTaggingService`)
- **第 1 级（本地规则，`lib/services/adult_classifier.dart`）**：
  - 纯函数 `isAdultContent({required String title, required String typeName, String remarks = '', String aiTags = ''})`：
    - 匹配 `typeName` 中的明确成人分类关键词：`伦理 / 成人 / 福利 / 情色 / 写真 / 里番 / 限制级 / 三级 / 午夜 / AV / 色情 / 涩`。
    - 匹配 `title` / `remarks` / `aiTags` 中的明确成人标记词（避免误伤正常影片如「成人礼」「成年人」：对「成人」仅在 `typeName` 或明确后缀/词组如「成人片/成人电影/成人动漫/成人向」中触发）。
  - 在 `CatalogDb.upsertVideos()` 写入时，若规则命中直接置 `is_adult = 1`；若已有记录被 AI 标为 `is_adult = 1`，增量 upsert 时**保留 `is_adult = 1`、`ai_tags`、`ai_tagged` 不被覆盖丢失**（改用 `ON CONFLICT(source_id, vod_id) DO UPDATE SET ...` 而非粗暴 `INSERT OR REPLACE`！）。
- **第 2 级（AI 批量打标签，`lib/services/ai_tagging_service.dart`）**：
  - 每次从 SQLite 取 25 部 `ai_tagged = 0` 的去重影片，拼接紧凑 JSON 数组发送给 `<baseUrl>/chat/completions`，要求严格输出 JSON 数组：`[{"key":"<normalized_title>","is_adult":false,"tags":["科幻","硬核","高分"]}]`。
  - 健壮解析：自动剥离 Markdown ```json 代码块，逐条更新同 `normalized_title` 下的全部记录（`ai_tags`、`ai_tagged = 1`，且 `is_adult = MAX(is_adult, aiIsAdult)`，防止漏标）。
  - 复用 `WindowService.getSystemProxy()` 构造代理感知 `Dio`。

### Decision 2: SQLite v3 无损迁移与过滤下沉
- `CatalogDb` 升至 `version: 3`：
  - `onUpgrade` 新增 `is_adult INTEGER NOT NULL DEFAULT 0`、`ai_tags TEXT NOT NULL DEFAULT ''`、`ai_tagged INTEGER NOT NULL DEFAULT 0` 三列及 `idx_videos_adult` 索引，并自动调用 `backfillAdultFlags()` 回扫存量数据。
  - `queryVideos()` 与 `searchLocal()` 新增 `bool excludeAdult = true` 参数，开启时在 `WHERE` 子句强制注入 `is_adult = 0`。
  - `searchLocal()` 的关键词匹配同时覆盖 `ai_tags LIKE ?`，使 AI 生成的语义标签立即可搜。

### Decision 3: 儿童保护配置与可选 PIN 码
- `ConfigService` 持久化 `v8tv.childProtection.v1`（默认 `true`）、`v8tv.childPin.v1`（默认空）、以及 `v8tv.aiTaggingConfig.v1`（JSON 存储 `enabled`、`autoTagOnIdle`、`baseUrl`、`apiKey`、`model`）。
- 关闭「儿童保护」时：若未设 PIN，弹出二次确认弹窗；若已设 4 位 PIN，弹出 PIN 输入框校验通过后才允许关闭。

## Risks / Trade-offs

- **[Risk] 原 `upsertVideos()` 使用 `ConflictAlgorithm.replace` 会把之前 AI 打好的 `ai_tags`/`ai_tagged`/`is_adult` 覆盖清零** → Mitigation：改为 `INSERT INTO videos (...) VALUES (...) ON CONFLICT(source_id, vod_id) DO UPDATE SET ..., is_adult = MAX(videos.is_adult, excluded.is_adult)`，既更新最新集数备注又完整保留 AI 标注！
- **[Risk] 小参数本地模型偶尔返回非标准 JSON 格式** → Mitigation：Prompt 明确示例 + 代码侧用正则提取最外层 `[...]` JSON 数组，单批失败不中断队列并记录清晰错误提示。
