## Context

此前视频源硬编码在 `lib/config/default_sources.dart` 中，`ConfigService` 仅在 `SharedPreferences` 为空时读取它，导致外部助理 Bot 更新源必须修改 Dart 代码并重新编译打包（动机见 `proposal.md`）。

## Goals / Non-Goals

**Goals:**
- 以标准 JSON 文件 `sources.json` 作为唯一权威源格式（支持数组 `[...]` 或带元数据对象 `{"version": 1, "updatedAt": "...", "sources": [...]}` 两种结构）。
- 支持「内置 asset 兜底 → 本机 `V8TV/sources.json` 热加载 → 远程订阅 URL 自动/手动同步」三层加载与智能合并。
- 将当前仓库最新 `视频源清单.md` 中的全部可用源整理写入 `sources.json`。

**Non-Goals:**
- 不实现自动执行外部 Bot 脚本（Bot 独立运行，只需更新仓库 `sources.json` 或本机 `V8TV/sources.json`）。
- 不引入第三方远程配置中心（直接复用 GitHub Raw URL 或任意 HTTP JSON 链接）。

## Decisions

### Decision 1: 兼容两种 `sources.json` 格式
为方便助理 Bot 或人工编写，`SourceSyncService.parseSourcesJson(String raw)` 同时兼容：
1. 带元数据的推荐格式：
   ```json
   {
     "version": 1,
     "updatedAt": "2026-12-31",
     "sources": [
       { "id": "ffzy", "name": "非凡资源", "api": "https://...", "priority": 1, "enabled": true, "remark": "" }
     ]
   }
   ```
2. 纯数组格式：`[ { "id": ..., "name": ..., "api": ... } ]`。

### Decision 2: 三层加载与智能合并 (`mergeSources`)
- **纯函数 `mergeSources({required List<Source> current, required List<Source> incoming})`**:
  - 建立 `currentById` 和 `currentByApi` 索引，保持 `current` 原始顺序不变。
  - 遍历 `incoming`：
    - 若在 `current` 中已存在（匹配 `id` 或归一化 `api`）：仅更新 `name`、`api`、`remark`，**严格保留 `current.enabled` 与 `current.priority`**；
    - 若不存在：追加至末尾并赋予递增 `priority`。
  - 未出现在 `incoming` 中的本地私有源保持原样。
  - 返回 `MergeResult(sources, addedCount, updatedCount)` 便于 UI 提示。
- **持久化**：统一以格式化 JSON（带 2 空格缩进，人类与 Bot 均易读易改）写入 `ApplicationSupport/com.v8en.tv/V8TV/sources.json`，同时保持 `SharedPreferences` 同步一份作为兜底。

### Decision 3: 远程订阅默认地址与异步刷新
- 默认订阅 URL：`https://raw.githubusercontent.com/SimonLiu2016/V8TVBox/main/sources.json`（持久化在 `SharedPreferences` 的 `v8tv.subscriptionUrl.v1` 中，用户可在设置页修改或清空关闭）。
- 启动完成后 3 秒在后台异步执行一次静默订阅同步（超时 8 秒，失败静默忽略，绝不阻塞首页或报错弹窗）；若本次合并有新增源，通知 `AppState` 刷新并触发后台 `CatalogCrawler` 增量采集。

## Risks / Trade-offs

- **[Risk] 国内网络访问 `raw.githubusercontent.com` 可能偶发超时** → Mitigation：后台同步超时 8s 且完全非阻塞，失败不影响本地 `sources.json` 正常使用；设置页允许用户随时填入镜像/自定义 JSON URL，或由本机 Bot 直接写入 `V8TV/sources.json`。
- **[Risk] Bot 直接修改本机 `V8TV/sources.json` 时写坏 JSON** → Mitigation：读取失败时捕获异常并安全回退至 `SharedPreferences` / 内置 `sources.json`，保证应用正常启动。
