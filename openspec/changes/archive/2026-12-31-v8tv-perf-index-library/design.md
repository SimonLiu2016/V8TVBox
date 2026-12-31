## Context

本变更承接已完成并提交的 `v8tv-netflix-redesign`（commit `ee79f8a`），针对首轮真机验收暴露的 8 项视觉/性能/内容短板与 3 项核心观影库需求进行系统升级（动机见 `proposal.md`）。

实测诊断事实：
1. 现有 `AppIcon.appiconset` 为不透明铺满正方形，缺少 macOS 图标网格约 100px 透明外边距与超椭圆圆角。
2. `SourceAggregator._aggregate()` 使用 `Future.wait()` 阻塞等待全部 26 个源（并发 4、超时 10s），且实测部分高优源（如 `bfzyapi`/`jszyapi`）响应超时，导致启动与搜索等待 15–30s。
3. 首页仅拉取 1 页后跨源去重合并为 ~30 条，分类页硬编码 `t=1`/`t=2` 且以 `items.length >= 20` 误判翻页结束。

## Goals / Non-Goals

**Goals:**
- 修复 Dock 图标圆角与比例、独立播放窗多余返回键、首页 Hero 清晰度，并扩展多分类导航（首页/电影/剧集/综艺/动漫/我的片单）。
- 建立本地 SQLite 影片元数据索引 + 后台空闲限速异步采集器，实现秒开首屏、海量分类浏览与默认毫秒级本地搜索（附带开关切换远程流式搜索）。
- 完整落地收藏、追剧（自动检测更新并显示「有更新」角标）、隐藏剧跨源过滤管理。
- 实现纯 Dart `.m3u8`/`.mp4` 离线下载器及本地优先播放。

**Non-Goals:**
- 不将全站几十万条影片一次性爬爆导致采集站封 IP（单源分批限速、可配置回填页数上限，优先保证最近更新与热门分类全覆盖）。
- 不依赖外部 `ffmpeg` 二进制做转封装（纯 Dart 下载 `.m3u8` + 本地重写播放列表即可由 `media_kit`/`libmpv` 原生播放）。
- 不做多设备云同步（全部本地持久化在 macOS Application Support 目录）。

## Decisions

### Decision 1: 本地统一索引采用 SQLite (`sqflite`)
- **选型**：在 `pubspec.yaml` 显式声明 `sqflite`、`path_provider`、`path`（均已在 `pubspec.lock` 中存在，支持 macOS 原生 SQLite）。
- **表结构（`v8tv_catalog.db`）**：
  - `videos`：`(normalized_title TEXT, source_id TEXT, vod_id INTEGER, title TEXT, type_id INTEGER, type_name TEXT, category_group TEXT, poster TEXT, slide_poster TEXT, remarks TEXT, year TEXT, area TEXT, rating TEXT, vod_time TEXT, updated_at INTEGER, PRIMARY KEY (source_id, vod_id))`；建立索引 `idx_videos_norm_title`、`idx_videos_cat_time (category_group, updated_at DESC)`、`idx_videos_title`。
  - `source_sync_state`：`(source_id TEXT PRIMARY KEY, last_page INTEGER, total_pages INTEGER, last_sync_at INTEGER, avg_latency_ms INTEGER, fail_count INTEGER, class_map_json TEXT)` —— 记录采集断点、各源分类映射与健康测速！
  - `favorites`：`(normalized_title TEXT PRIMARY KEY, item_json TEXT, created_at INTEGER)`
  - `following`：`(normalized_title TEXT PRIMARY KEY, item_json TEXT, last_remarks TEXT, latest_remarks TEXT, has_update INTEGER, updated_at INTEGER)`
  - `hidden_items`：`(normalized_title TEXT PRIMARY KEY, item_json TEXT, created_at INTEGER)`
  - `downloads`：`(id TEXT PRIMARY KEY, vod_id INTEGER, source_id TEXT, normalized_title TEXT, title TEXT, poster TEXT, source_name TEXT, ep_name TEXT, ep_url TEXT, local_path TEXT, status TEXT, progress REAL, total_segments INTEGER, done_segments INTEGER, bytes_downloaded INTEGER, error TEXT, created_at INTEGER)`
- **优势**：
  - 统一把影片索引、收藏、追剧、隐藏、下载状态全纳入同一个 ACID 事务库，查询/去重/隐藏过滤可在 SQL 层一步完成（`WHERE normalized_title NOT IN (SELECT normalized_title FROM hidden_items)`），毫秒级响应！

### Decision 2: 空闲后台异步采集器 (`CatalogCrawler`) 与源健康排序
- **策略**：
  - 启动 2 秒后（确保首屏渲染完毕）自动开启低优先级后台同步任务：
    1. **快速增量轮**：按源健康度排序，并发 3，拉取每个启用源的 `ac=list`（缓存 `class` 分类树映射表）+ `ac=videolist&pg=1..3`（最新更新），每源间隔 200ms 温和限速，快速产出最新片单并触发追剧更新检测。
    2. **空闲深度回填轮**：按 `source_sync_state.last_page` 断点续采，每源最多回填至 15 页（每页 20 条 × 20+ 源 = 数千部去重影片），单页间隔 400ms，支持用户随时暂停/恢复/手动触发同步。
  - **分类归一化 (`category_group`)**：根据 `type_name` 关键词统一映射到 4 大主类（`movie` / `drama` / `variety` / `anime` / `other`），彻底解决各采集站 `type_id` 不一致导致分类页漏片的问题！
  - **追剧更新联动**：每次 `videos` 写入/更新时，自动比对 `following` 表中同 `normalized_title` 的 `last_remarks`；若新 `remarks` 非空且与 `last_remarks` 不同，立即置 `has_update = 1` 并通知 UI 刷新「有更新」角标。

### Decision 3: 流式远程聚合与搜索「使用本地索引」开关
- `SourceAggregator` 新增 `streamSearch()` / `streamList()`（并发 8，单源超时 5s，按源健康度优先调度），每收到一个成功源立即向 UI `yield` 增量去重结果。
- `SearchPage` 顶部搜索条旁放置 `Checkbox`「使用本地索引」（默认 `true`）：
  - `true` → 调用 `CatalogDb.search(keyword)`（自动排除 `hidden_items`），耗时 < 10ms；结果下方提供「同时从远程源搜索更多」快捷按钮。
  - `false` → 调用 `AppState.searchRemoteStream(keyword)` 实时流式展示远程结果。

### Decision 4: 纯 Dart 原生 HLS `.m3u8` / `.mp4` 离线下载器 + 本地优先播放
- **下载流程**：
  1. 先经 `PlayUrlResolver.resolve(episode)` 拿到真实媒体直链。
  2. 若为 `.mp4`/直链视频：用 `Dio.download` 写入 `ApplicationSupport/V8TV/downloads/<id>/video.mp4`，支持 `CancelToken` 取消与进度回调。
  3. 若为 `.m3u8`：
     - 拉取主 m3u8（若为 Master Playlist 含 `#EXT-X-STREAM-INF`，自动选择最高码率子 Playlist）。
     - 若含 `#EXT-X-KEY`（AES-128），下载密钥文件保存为 `enc.key` 并改写 URI 为相对路径 `enc.key`。
     - 提取全部 `.ts`/`.m4s` 分片 URL，并发 4 协程下载为 `seg_00001.ts`…，实时更新 `done_segments / total_segments` 进度。
     - 生成本地 `index.m3u8`（所有分片 URI 改为本地相对文件名），写入 `downloads` 表 `status = completed, local_path = .../index.m3u8`。
- **本地优先播放**：
  - `PlayerLaunchPayload` 新增可选字段 `localFilePath`（或 `Episode` 播放前查 `DownloadService.findCompletedLocalPath(vodId, epName, epUrl)`）。
  - 独立播放窗口启动时若检测到 `localFilePath` 非空且文件存在，直接跳过 `PlayUrlResolver`，调用 `_pc.play(localFilePath)`，并在顶部栏展示绿色「本地已下载」标签；若文件已丢失则自动回退在线流播放。

### Decision 5: macOS 标准圆角图标 & 清晰双层 Hero
- **AppIcon**：用 Python Pillow/CoreGraphics 对现有高质感 V8TV 图标做标准 macOS 图标裁切：在 `1024×1024` 透明 RGBA 画布中居中绘制 `824×824` 超椭圆圆角（`r=184`）+ 柔和底部投影，再导出 7 档位 RGBA PNG。
- **Hero 重构**：底层使用 `ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28))` + 暗角渐变营造宽屏影院氛围，右侧展示 `210×310` 原比例高清 `V8PosterImage` 实体海报卡（带微弱白边与深阴影），左侧展示片名、标签与「立即播放 / 更多信息 / 收藏」三按钮；若条目自带横版 `slidePoster` 则优先全幅清晰展示。

## Risks / Trade-offs

- **[Risk] 后台采集触发部分采集站限流或 WAF** → Mitigation：后台采集严格限速（并发 3、单页延迟 300–400ms、单源超时 6s），遇到连续失败 3 次的源自动跳过本轮冷却，不影响前台点播。
- **[Risk] 独立播放窗口是独立 Flutter Engine，如何感知本地下载路径与更新状态** → Mitigation：由主窗口在构造 `PlayerLaunchPayload` 时同步解析各集对应的 `localFilePath` 传入播放窗口，播放窗口零额外 DB 锁竞争即可直接本地优先播放。
- **[Risk] macOS 沙盒下 SQLite 与下载目录写入权限** → Mitigation：统一使用 `path_provider.getApplicationSupportDirectory()`（位于应用自身沙盒容器内，macOS 沙盒原生允许读写，无需额外 entitlement）。
