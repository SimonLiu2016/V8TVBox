## 1. 视觉细节修正与多分类导航

- [x] 1.1 按 Apple macOS HIG 规范重制 `AppIcon.appiconset` 全套 7 尺寸 RGBA PNG（1024 画布内居中 824×824 圆角矩形 + 透明外边距 + 柔和投影），消除程序坞图标过大与直角问题
- [x] 1.2 修改 `lib/ui/player/player_page.dart`：独立原生播放窗口模式下隐藏顶部标题前多余的返回箭头按钮（仅保留系统红黄绿关闭键与 Esc 关闭）
- [x] 1.3 重构 `lib/ui/home/home_page.dart` 首页 Hero 轮播：底层柔焦模糊氛围背景 + 右侧原比例高清 2:3 实体海报卡（优先支持 `vod_pic_slide`），彻底消除拉伸模糊
- [x] 1.4 扩展 `lib/ui/main_shell.dart` 顶栏导航为「首页、电影、剧集、综艺、动漫、我的片单」，右侧整合「搜索、下载、设置」入口

## 2. 本地 SQLite 索引、后台异步采集与流式检索

- [x] 2.1 在 `pubspec.yaml` 显式声明 `sqflite`、`path_provider`、`path` 依赖；扩展 `VideoItem` 支持 `slidePoster` 与 `categoryGroup` 分类归一化
- [x] 2.2 新增 `lib/services/catalog_db.dart`：封装 `v8tv_catalog.db`（`videos`、`source_sync_state`、`favorites`、`following`、`hidden_items`、`downloads` 六张表及查询索引、按归一化标题自动排除隐藏剧的 SQL 查询）
- [x] 2.3 新增 `lib/services/catalog_crawler.dart`：实现启动空闲延迟后的低优先级限速后台异步采集（快速增量轮 + 断点续采回填轮 + 源耗时与健康度记录 + 追剧更新自动比对），并在 `SettingsPage` 展示索引统计与暂停/恢复/重建控制
- [x] 2.4 升级 `lib/services/source_aggregator.dart` 与 `lib/state/app_state.dart`：新增 `streamSearch()` / `streamList()` 流式增量远程聚合（并发 8、5s 超时）；首页与分类页优先秒开展示本地索引并支持海量多页加载
- [x] 2.5 更新 `lib/ui/category/search_page.dart`：新增「使用本地索引」勾选框（默认勾选，毫秒级检索本地 SQLite 并提供追加远程搜索入口；取消勾选时直接流式远程检索）

## 3. 收藏、追剧（有更新提醒）与隐藏剧管理

- [x] 3.1 新增 `lib/services/user_library_service.dart`（或整合至 `AppState`）：管理收藏、追剧（`hasUpdate` 检测与查看详情自动消标）、隐藏剧（按 `normalizedTitle` 跨源自动过滤）
- [x] 3.2 在 `DetailPage`、`HomePage` Hero 与 `VideoCard` / `PosterCard` 上接入收藏、追剧、隐藏操作按钮及醒目的「有更新」角标
- [x] 3.3 新增 `lib/ui/library/my_list_page.dart`（「我的片单」页面）：分 Tab 展示「追剧（带更新高亮）」「收藏」「已隐藏（支持一键取消隐藏恢复）」

## 4. 纯 Dart 离线下载器与本地优先播放

- [x] 4.1 新增 `lib/services/download_service.dart`：实现纯 Dart `.mp4` 与 HLS `.m3u8`（含 Master Playlist、AES-128 Key 与并发分片下载、本地 `index.m3u8` 重写）下载队列、实时进度/取消/删除及本地路径索引
- [x] 4.2 新增 `lib/ui/library/downloads_page.dart` 下载管理页面，并在 `DetailPage` 选集网格上增加单集下载按钮与已下载状态标识
- [x] 4.3 扩展 `PlayerLaunchPayload` 与 `PlayerPage`：播放前自动查询 `DownloadService` 本地已下载路径，命中且文件存在时跳过网络解析直接播放本地文件，并在播放器顶栏显示「本地已下载」标签；本地文件缺失时自动回退在线播放

## 5. 测试与 macOS 全链路构建验收

- [x] 5.1 补充单元测试（`test/`）：覆盖分类归一化、`CatalogDb` 索引与隐藏过滤、追剧更新检测、本地优先播放与 HLS m3u8 重写逻辑
- [x] 5.2 运行 `flutter analyze`、`flutter test` 与 `flutter build macos --debug`，全部通过后启动 `V8TV.app` 进行实机验收
