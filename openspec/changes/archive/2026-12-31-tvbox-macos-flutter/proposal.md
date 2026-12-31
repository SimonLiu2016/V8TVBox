## Why

用户想做一个 TVBox 类影视应用，能在 macOS 和 Android 上运行，视频源来自本仓库已验证的 33 个 Maccms 采集站（26 个可用）。目标是一个 Netflix 风格、无需复杂功能、界面和体验优先的播放器。当前仓库为空（仅一个 commit、一份视频源清单），没有任何现成代码，属于从零起步的绿地项目。

先做 macOS 版并验证稳定，再考虑 Android TV 版。

## What Changes

- 新增一个 **Flutter 桌面（macOS）应用**「冬瓜TV」，作为影视聚合播放器。
- 从本仓库的 Maccms 视频源（26 个可用源）聚合视频：支持**分类浏览**、**搜索**、**详情页**、**在线播放**（m3u8 / mp4 直链 + 免密钥分享直链）。
- 使用内置 **播放器**（基于 `media_kit`，libmpv 内核），支持进度记忆、画中画、全屏、倍速、选集、切换来源线路。
- 提供 **Netflix 风格 UI**：暗色主题、横向海报轮播（Carousel）、卡片网格、顶部导航、沉浸式详情页、键盘/遥控器导航（D-pad 焦点）。
- 提供 **数据层**：Maccms API 客户端 + 多源容错（超时/失败自动换源）+ 本地缓存与播放进度持久化。
- 技术选型：**Flutter**（macOS 桌面优先，后续可复用到 Android TV），播放内核 `media_kit`，HTTP 客户端 `dio`，持久化 `shared_preferences` / `sqflite`，缓存用内存 LRU。
- 配置层：内置一份默认源清单（来自 `dongguaTV-视频源清单.md`），支持在 UI 里管理（增删源、排序、启用/禁用）。

## Capabilities

### New Capabilities

- `tvbox-app`：应用外壳与配置 —— 应用生命周期、默认源清单加载、设置页、源管理（增删/排序/启用）。
- `tvbox-sources`：Maccms 采集站接入 —— API 客户端、分类获取、列表/详情/搜索、多源容错与去重、解析与归一化。
- `tvbox-library`：浏览与检索 —— Netflix 风格首页（轮播 + 行）、分类浏览、搜索页、详情页。
- `tvbox-playback`：播放体验 —— `media_kit` 播放器、线路/选集切换、进度记忆、画中画、全屏、快捷键。

### Modified Capabilities

（无，仓库尚无既有 spec。）

## Impact

- **新代码**：在仓库根新增 Flutter 工程（`lib/`、`macos/` 平台目录、`pubspec.yaml`）。
- **依赖**：Flutter 3.35.x、Dart 3.9；`media_kit` + `media_kit_video` + `media_kit_libs_video`（macOS 为 `media_kit_libs_macos_video`）、`dio`、`shared_preferences`、`sqflite`、`cached_network_image`、`provider`/`riverpod`、`m3u8`（解析线路）。
- **构建**：macOS 桌面目标（`flutter run -d macos` / `flutter build macos`）；CI/打包暂不做，先本地运行验证。
- **外部服务**：运行时需访问 26 个第三方采集站；无后端、无鉴权。
- **不改动**：`dongguaTV-视频源清单.md` 保持为参考文档；不引入任何自有后端。
