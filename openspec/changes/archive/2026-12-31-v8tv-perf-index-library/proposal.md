## Why

首轮真机验收后，发现 8 项体验与性能短板及 3 项高频个人观影库需求：Dock 图标因缺少透明边距和圆角显得过大；独立播放窗口标题前存在多余返回箭头；首页宽屏 Hero 拉伸竖版小海报导致模糊；30+ 源同步阻塞等待使启动与搜索耗时 15–30 秒，且单页强去重与硬编码 `type_id` 导致电影/剧集仅展示不到 30 部、类别也只有电影与剧集。同时，作为日常主力桌面观影客户端，迫切需要**后台异步采集+本地索引秒搜秒开**、**收藏**、**追剧（含更新检测角标）**、**隐藏已看剧集**以及**离线下载与本地优先播放**。

## What Changes

- **视觉细节与多分类导航打磨**：
  - 按 Apple macOS HIG 图标网格重制 `AppIcon.appiconset` 全套 7 尺寸 RGBA PNG（约 824×824 超椭圆圆角 + 透明外边距 + 柔和投影），与程序坞其他原生图标视觉齐平。
  - 独立原生播放窗口顶部栏隐藏多余的回退箭头（保留系统红黄绿关闭按钮与 `Esc` 关闭）；仅非独立窗口降级模式保留返回箭头。
  - 重构首页 Hero 轮播为电影级宽屏布局：柔焦模糊氛围背景 + 右侧原比例高清 2:3 实体海报卡（若有横版 `vod_pic_slide` 则优先全幅展示），彻底消除拉伸模糊。
  - 扩展顶部导航为：**首页、电影、剧集、综艺、动漫、我的片单**（右侧保留搜索、下载管理、设置入口），并修复分类页按分类名映射各源真实 `type_id` 与分页判断（`page < pageCount`），解除 30 条上限。
- **后台异步采集、本地 SQLite 统一索引与流式检索**：
  - 引入本地 SQLite 数据库（`sqflite`），将各源的文本元数据（片名、归一化标题、分类、海报 URL、年份、地区、评分、更新备注、来源 ID、更新时间等，不存大图和视频）统一结构化缓存建索引。
  - 软件启动且空闲时启动低优先级、限速、可暂停/续传的后台异步采集器（优先增量同步近 24–72h 更新 + 分页回填，并记录源健康度与耗时，自动降权慢/失效源）。
  - 首页与分类页优先秒开展示本地索引/缓存，后台静默增量刷新；远程聚合升级为流式增量推送（`Stream` + 并发 8 + 5s 超时），不再死等所有慢源。
  - 搜索页新增 **「使用本地索引」开关（默认勾选）**：勾选时毫秒级查本地 SQLite（并支持一键追加远程搜索）；取消勾选时直接流式远程检索全部启用源。
- **收藏、追剧（更新提醒）与隐藏剧列表**：
  - **收藏（我的片单）**：支持在 Hero、详情页、卡片快捷收藏/取消，离线可浏览。
  - **追剧与更新检测**：支持加入「追剧」列表，后台索引同步或启动检测时比对最新 `vod_remarks` / 更新时间；有新集更新时自动在卡片上展示醒目 **「有更新」** 标签，点进详情查看或播放后自动标记已读。
  - **隐藏剧列表**：支持将已看或不想再看到的影片加入「隐藏列表」（按归一化片名跨源生效），在首页、分类、搜索结果中自动过滤隐藏；在「我的片单 → 已隐藏」中随时查看并取消隐藏。
- **离线下载与本地优先播放**：
  - 实现纯 Dart 原生下载器（零外部 `ffmpeg` 依赖）：`.mp4` 直连流式下载；`.m3u8` 解析分片（含 AES-128 Key）并发下载到本地目录并重写本地 `index.m3u8`。
  - 提供下载管理视图（下载队列、实时进度/速度、暂停/取消、删除释放空间）及详情页选集下载按钮/已下载标记。
  - **本地优先播放**：点击播放任意剧集时先查询本地下载索引，若已下载且文件完整存在，直接将本地路径交给 `media_kit` 离线播放，并在播放器顶栏显示「本地已下载」标识。

## Capabilities

### New Capabilities

- `v8tv-ui-polish`: macOS 标准圆角透明边距 Dock 图标、独立播放窗去多余返回键、清晰双层电影感 Hero 与多分类导航修复。
- `v8tv-local-catalog-index`: 本地 SQLite 影片元数据索引、空闲后台异步采集与增量同步、流式远程聚合及搜索页「使用本地索引」开关。
- `v8tv-user-collections`: 收藏（我的片单）、追剧列表与「有更新」检测提醒、隐藏剧跨源自动过滤与恢复管理。
- `v8tv-offline-downloads`: 纯 Dart `.m3u8`/`.mp4` 离线下载器、下载管理面板与已下载视频本地优先播放。

### Modified Capabilities

<!-- 仓库 openspec/specs/ 尚无已归档主规格，全部以 New Capabilities 声明 -->

## Impact

- **依赖**：`pubspec.yaml` 显式引入 `sqflite` 与 `path_provider`、`path`（均已在现有 `pubspec.lock` 传递依赖树中，零额外原生冲突）。
- **数据与服务层**：新增 `lib/services/catalog_db.dart`、`lib/services/catalog_crawler.dart`、`lib/services/user_library_service.dart`、`lib/services/download_service.dart`；重构 `lib/services/source_aggregator.dart`、`lib/state/app_state.dart`。
- **UI 层**：更新 `lib/ui/main_shell.dart`、`lib/ui/home/home_page.dart`、`lib/ui/category/category_page.dart`、`lib/ui/category/search_page.dart`、`lib/ui/detail/detail_page.dart`、`lib/ui/player/player_page.dart`、`lib/ui/widgets/cards.dart`、`lib/ui/settings/settings_page.dart`；新增 `lib/ui/library/my_list_page.dart`、`lib/ui/library/downloads_page.dart`。
- **macOS 资源**：重新生成带透明边距与 macOS 圆角遮罩的 `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_*.png`。
