## Context

承接 `v8tv-perf-index-library`（commit `7808fa3`）。实测本地 `v8tv_catalog.db` 表明：单张海报均重 ~37 KB；1,353 部去重片中 99.85% 有海报 URL，但 `www.imgzy360.com:7788`（438 条）因 TLS `UNEXPECTED_EOF_WHILE_READING` 失败且缺乏多源海报 Fallback 导致部分卡片变灰块；同时本地库内 `area` 存在「中国大陆 / 大陆」「台湾 / 中国台湾」别名，`year` 与 `type_name` 分布清晰，适合做 SQL 层多维筛选。

## Goals / Non-Goals

**Goals:**
- 聚合多源候选海报 URL，自动绕过坏图床，显著降低列表缺图率。
- 提供 300 MB LRU 上限的本地持久化海报缓存及设置页管理（查看占用/清理/空闲预热）。
- 搜索页新增类型、国家/地区、上映年份多维度标签过滤，支持纯标签筛选与关键词联合检索。

**Non-Goals:**
- 不做图片有损重编码压缩（原图平均仅 37 KB，直接保留原图画质最清晰且零 CPU 开销）。
- 不强制一次性全量下载全部万级海报（采用按需落盘 + 可选限速空闲预热，避免占满带宽）。

## Decisions

### Decision 1: SQL 聚合多源候选海报 + 运行期坏域名降权
- `CatalogDb` 的 `queryVideos()` / `searchLocal()` 改用 `GROUP_CONCAT(DISTINCT poster)` 返回该归一化片名对应的全部非空候选海报 URL，并解析到 `VideoItem.fallbackPosters`。
- `PosterCacheService` 维护内存级坏域名计数器 `_badHostFailures`（如某域名连续失败 >= 2 次，自动将其 URL 排序到候选列表末尾）。
- `V8PosterImage` 接收 `imageUrl` + `fallbackUrls`：先查 `PosterCacheService.getCachedFile(url)`（命中则 `Image.file` 0ms 秒出图）；未命中时按健康优先级逐个通过 `PosterCacheService.fetchAndCache(url)` 下载落盘，单张失败立即无感切换下一张候选图。

### Decision 2: 300 MB LRU 本地海报缓存 (`PosterCacheService`)
- 缓存目录：`ApplicationSupport/V8TV/posters/`，文件名使用 URL 的 SHA-1/稳定哈希 + 扩展名（`.jpg` / `.webp` / `.png`）。
- 并发去重：同一 URL 正在下载时复用同一个 `Future<File?>`，避免滚动列表重复请求。
- LRU 淘汰：每累计写入 100 张或启动检查时统计目录总字节数，若超过 `300 * 1024 * 1024`（300 MB），按文件 `lastAccessed` / `lastModified` 升序删至 240 MB（80% 水位）。
- 后台轻量预热：首页或采集器写入新片后，可在后台以并发 2 静默预缓存前 120 部可见影片的主海报（失败自动切下一候选 URL）。

### Decision 3: 搜索页多维度组合筛选 (`SearchFilter`)
- 定义不可变模型 `SearchFilter { categoryGroup, area, year }`：
  - `categoryGroup`：`''`（全部）| `'movie'` | `'drama'` | `'variety'` | `'anime'` | `'short'`（匹配 `短剧/漫剧`）
  - `area` 别名归一化匹配：`'中国大陆'` 匹配 `area IN ('中国大陆', '大陆', '内地', '中国')` 或 `LIKE '%大陆%'`；`'中国台湾'` 匹配 `LIKE '%台湾%'`；`'中国香港'` 匹配 `LIKE '%香港%'`；其他地区精确或 `LIKE` 匹配。
  - `year` 区间匹配：单年份（`2026`..`2021`）、`'2020s'`（`2020`–`2029`）、`'2010s'`（`2010`–`2019`）、`'earlier'`（`< 2010` 且非空非 `'0'`）。
- `CatalogDb.searchLocal(keyword, filter: ...)` 支持 `keyword` 为空但 `filter.hasAny` 为 `true` 的纯筛选模式，SQL 层直接过滤并自动排除 `hidden_items`。
- 远程流式检索结果同样在合并前套用 `filter.matches(item)`，保证本地/远程体验一致。

## Risks / Trade-offs

- **[Risk] `GROUP_CONCAT` 默认分隔符 `,` 可能出现在极少数带逗号的图片 URL 中** → Mitigation：使用 `GROUP_CONCAT(DISTINCT poster, '||')` 自定义分隔符 `||`，彻底避免 URL 含逗号截断。
- **[Risk] 列表快速滚动时大量并发图片下载可能卡顿主线程** → Mitigation：`PosterCacheService` 内部用并发上限 6 的任务队列调度，且图片解码由 Flutter 引擎异步完成。
