## Why

实测发现视频列表中出现部分电影无图片的核心原因有两个：一是部分采集站图床存在 TLS 握手异常（如 `www.imgzy360.com:7788` 占 438 条记录直接报错）；二是同片在多源去重时只保留了单个 `poster` URL，一旦抽中失效图床就不会自动回退至其他健康源的完好海报。同时，单张海报实测仅约 37 KB，本地缓存 300 MB 即可稳存约 8,000 张海报实现 0ms 秒开。另外，当前搜索页仅支持纯关键词检索，缺少按**类型、国家/地区、上映年份**等多维度组合筛选的能力。

## What Changes

- **多源候选海报自动 Fallback + 坏图床动态降权**：
  - `VideoItem` 新增 `fallbackPosters` 列表；`CatalogDb` 查询去重影片时通过 `GROUP_CONCAT(DISTINCT poster)` 聚合该片在所有源中的全部候选海报 URL，并自动将运行期加载失败的坏图床域名降权排后。
  - `V8PosterImage` 渲染时若第 1 张候选图加载失败，自动无感回退尝试下一张候选海报，直到展示出完好图片。
- **可控本地海报持久化缓存（300 MB LRU 上限）**：
  - 新增 `PosterCacheService`：将加载成功或后台空闲预热的海报持久化落盘至 `ApplicationSupport/V8TV/posters/`，再次展示直接零网络延迟读本地文件；超过 300 MB 上限时按最久未访问（LRU）自动清理。
  - 在设置页展示海报缓存当前文件数与磁盘占用大小，支持一键清理与手动预缓存。
- **搜索页多维度标签检索与过滤（类型、国家/地区、上映年份）**：
  - 在 `SearchPage` 增加清晰紧凑的多维度筛选标签条：**大类/类型**（全部、电影、剧集、综艺、动漫、短剧等）、**国家/地区**（全部、中国大陆、中国香港、中国台湾、美国、日本、韩国、英国、泰国等，自动兼容「大陆/中国大陆」「台湾/中国台湾」等别名）、**上映年份**（全部、2026、2025、2024、2023、2022、2020s、2010s、更早）。
  - 支持**纯标签组合筛选**（无需输入关键词即可按「2026 + 美国 + 电影」毫秒级检索本地索引）以及**关键词 + 标签联合过滤**（本地索引与远程流式搜索均生效），并提供一键重置筛选按钮。

## Capabilities

### New Capabilities

- `v8tv-poster-cache`: 多源候选海报自动 Fallback、坏图床动态降权与 300 MB LRU 本地海报持久化缓存管理。
- `v8tv-faceted-search`: 搜索页按类型、国家/地区、上映年份多维度标签检索与过滤（支持无关键词纯筛选及关键词联合过滤）。

### Modified Capabilities

<!-- 仓库 openspec/specs/ 尚无已归档主规格，全部以 New Capabilities 声明 -->

## Impact

- **数据与模型层**：`lib/models/models.dart`、`lib/services/catalog_db.dart`、新增 `lib/services/poster_cache_service.dart`、`lib/state/app_state.dart`。
- **UI 层**：`lib/ui/widgets/poster_image.dart`、`lib/ui/widgets/cards.dart`、`lib/ui/home/home_page.dart`、`lib/ui/detail/detail_page.dart`、`lib/ui/category/search_page.dart`、`lib/ui/settings/settings_page.dart`。
- **构建部署**：完成后通过 `./scripts/release.sh` 本地构建 Release 并替换 `/Applications/V8TV.app`。
