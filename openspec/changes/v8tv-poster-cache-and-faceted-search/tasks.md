## 1. 多源候选海报 Fallback 与本地缓存服务

- [x] 1.1 扩展 `lib/models/models.dart` 中 `VideoItem` 新增 `fallbackPosters` 字段及 `allPosters` 便捷属性，并支持 `short`（短剧/漫剧）分类识别
- [x] 1.2 新增 `lib/services/poster_cache_service.dart`：实现 300 MB LRU 本地持久化海报缓存（`ApplicationSupport/V8TV/posters/`）、并发请求去重、坏图床域名动态降权、多候选 URL 自动顺序回退、缓存占用统计与一键清理
- [x] 1.3 更新 `lib/services/catalog_db.dart`：在 `queryVideos()` 与 `searchLocal()` 中用 `GROUP_CONCAT(DISTINCT poster, '||')` 聚合多源候选海报，并封装 `SearchFilter` 多维条件 SQL 查询（支持无关键词纯标签筛选与地区别名/年份区间匹配）
- [x] 1.4 升级 `lib/ui/widgets/poster_image.dart` 与 `cards.dart`/`home_page.dart`/`detail_page.dart`：接入 `PosterCacheService` 本地优先渲染与多源候选海报自动 Fallback

## 2. 搜索页多维度筛选标签与设置页缓存管理

- [x] 2.1 更新 `lib/state/app_state.dart`：集成 `PosterCacheService`，升级 `search()` 支持 `SearchFilter`（兼容本地索引纯标签/联合检索与远程流式过滤），并联动后台预热首屏海报缓存
- [x] 2.2 升级 `lib/ui/category/search_page.dart`：新增「类型 / 国家地区 / 上映年份」三行紧凑筛选标签与一键重置按钮，支持无关键词直接筛选及关键词联合检索
- [x] 2.3 更新 `lib/ui/settings/settings_page.dart`：新增「本地海报缓存」卡片，展示已缓存张数与磁盘占用（上限 300 MB），支持一键清理与预缓存

## 3. 测试、Release 构建与替换本地应用

- [x] 3.1 补充单元测试（`test/`）：覆盖 `SearchFilter` 地区别名/年份区间匹配、`PosterCacheService` 坏域名降权与多源 Fallback 顺序逻辑
- [x] 3.2 运行本地发布脚本 `./scripts/release.sh --patch --no-push --no-release --no-changelog -y`（含 `flutter analyze` + `flutter test` + Release 构建 + 替换 `/Applications/V8TV.app`）并启动验收
