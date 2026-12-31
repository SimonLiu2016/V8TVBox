## Why

当前 macOS 客户端存在 6 个影响日常使用与产品质感的核心问题：品牌仍残留「冬瓜TV」且使用 Flutter 默认桌面图标；原生灰白标题栏破坏暗色沉浸感，页面堆叠多层 AppBar 且缺少 Netflix 桌面端视觉与 Hover 体验；列表接口误用 `ac=list` 导致首页与分类页完全无海报/缩略图；播放页直接占用主窗口导致观影时无法浏览其他影片；以及播放页 `dispose()` 异常跳过 `libmpv` 释放，导致退出播放后声音仍在后台持续播放。

需要将客户端全面升级为 **V8TV** 品牌，修复无图与音频泄漏缺陷，并重构为无标题栏 Netflix 风格 UI + 独立原生播放窗口架构。

## What Changes

- **品牌全面更名为 V8TV & 自定义桌面图标**：
  - **BREAKING**：更新 macOS `PRODUCT_NAME` 为 `V8TV`、`PRODUCT_BUNDLE_IDENTIFIER` 为 `com.v8tv.app`（沙盒目录随之变更，首次升级后本地配置将重新初始化）。
  - 替换全部 UI 文案、菜单栏标题及发布脚本 `scripts/release.sh` 中的「冬瓜TV」/`tvbox` 标识。
  - 设计并替换 `macos/Runner/Assets.xcassets/AppIcon.appiconset/` 下全套 7 个尺寸的自定义 V8TV 桌面图标（暗黑底 + Netflix 红几何字标）。
- **无标题栏沉浸式窗口 & Netflix 风格 UI**：
  - 配置 `MainFlutterWindow.swift` 隐藏系统标题栏（`.fullSizeContentView` + `titlebarAppearsTransparent = true` + `titleVisibility = .hidden`），在 Flutter 顶栏左侧预留交通灯安全区并提供窗口拖拽区域。
  - 重构主框架为单层透明悬浮顶栏（随滚动渐变为不透明深黑），整合内联搜索与设置入口，移除分类/搜索/设置子页多余的 `AppBar`。
  - 升级首页为全幅高占比 Hero 大海报 + 多分类横向 Rail + 左右翻页按钮 + 鼠标 Hover 浮起放大动效。
  - 保留独立沉浸式详情页，适配无标题栏顶部布局，并将线路切换与选集网格直接内联展示在详情页内。
- **修复首页与分类页无海报/缩略图**：
  - `MaccmsClient.getList()` 由 `ac=list` 切换为 `ac=videolist`，使列表项返回完整的 `vod_pic`、`vod_year`、`vod_area`、`vod_score` 字段；`getCategories()` 继续使用 `ac=list` 拉取分类树。
  - 在 `macos/Runner/Info.plist` 配置 `NSAppTransportSecurity`（`NSAllowsArbitraryLoads`），并为 `CachedNetworkImage` 补充标准 `User-Agent` 请求头，兼容 `http://` 与防盗链图床。
- **独立原生播放窗口（单播复用） & 根治退出残音**：
  - 在 macOS 原生层实现 `PlayerWindowManager.swift`，通过 `MethodChannel` 打开无边框纯黑独立 `NSWindow`（承载独立 `FlutterViewController`），实现「看电影的同时在主窗口自由浏览/搜索」。
  - 采用单播放窗复用策略：当播放窗口已打开时，在主窗口点击新影片直接切换该窗口播放内容并置前，避免多窗口声音重叠。
  - 将原无效的 `keep-open` 画中画按钮替换为真正的 macOS 窗口置顶（`NSWindow.Level.floating`）。
  - 彻底修复 `PlayerPage.dispose()` 中违规调用 `context.read<PlaybackStore>()` 导致 `_pc.dispose()` 被跳过的缺陷；统一管理所有 `StreamSubscription`，并在关闭窗口/点击返回时先同步 `stop()` + 落盘进度 + `dispose()` 再销毁播放窗口与 Engine，保证零音频与进程泄漏。

## Capabilities

### New Capabilities

- `v8tv-branding`: V8TV 品牌标识、macOS 工程元数据、发布脚本命名与自定义全尺寸 AppIcon。
- `v8tv-netflix-ui`: macOS 无标题栏沉浸窗口、Netflix 风格悬浮顶栏、全幅 Hero、多分类 Rail、Hover 交互与独立沉浸式详情页。
- `v8tv-poster-loading`: Maccms `ac=videolist` 完整列表与海报拉取、ATS HTTP 兼容与图片加载容错。
- `v8tv-player-window`: macOS 独立原生播放窗口（单窗复用）、跨窗通信、窗口置顶悬浮与零残音销毁生命周期。

### Modified Capabilities

<!-- 仓库 openspec/specs/ 尚无已归档的主规格，所有变更以 New Capabilities 声明 -->

## Impact

- **Flutter 代码**：`lib/main.dart`、`lib/theme/app_theme.dart`、`lib/data/maccms_client.dart`、`lib/services/playback.dart`、`lib/ui/main_shell.dart`、`lib/ui/home/home_page.dart`、`lib/ui/category/`、`lib/ui/detail/detail_page.dart`、`lib/ui/player/player_page.dart`、`lib/ui/settings/settings_page.dart`、`lib/ui/widgets/`，以及新增播放窗口桥接服务与入口。
- **macOS 原生代码与资源**：`macos/Runner/MainFlutterWindow.swift`、`macos/Runner/AppDelegate.swift`、新增 `macos/Runner/PlayerWindowManager.swift`、`macos/Runner/Info.plist`、`macos/Runner/Configs/AppInfo.xcconfig`、`macos/Runner/Assets.xcassets/AppIcon.appiconset/*`、`macos/Runner.xcodeproj/project.pbxproj`。
- **构建与发布**：`scripts/release.sh`、`README.md`、相关单元测试与 widget 测试。
- **外部依赖**：无新增高风险第三方原生多窗口插件（采用自研轻量 Swift `PlayerWindowManager` + `MethodChannel`）。
