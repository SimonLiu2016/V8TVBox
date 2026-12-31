## Context

本变更基于现有 Flutter macOS 客户端（`main` 分支 `4a04f4a`）。现有实现存在 6 个明确问题（动机见 `proposal.md`），其中两项为已定位的代码级 Bug：
1. `lib/data/maccms_client.dart` 中 `getList()` 使用 `ac=list`，实测采集站仅返回轻量字段，不包含 `vod_pic`，导致首页/分类全无海报。
2. `lib/ui/player/player_page.dart` 中 `dispose()` 在已失活的 `BuildContext` 上调用 `context.read<PlaybackStore>()` 抛出异常，导致 `_pc.dispose()` 被跳过，底层 `libmpv` 继续在后台播放声音。

技术栈约束：保持 Flutter + `media_kit` + `dio` + `provider` + `shared_preferences` + `cached_network_image`，目标平台优先 macOS 10.15+。

## Goals / Non-Goals

**Goals:**
- 将品牌、工程元数据、发布脚本与桌面图标完整切换为 **V8TV**。
- 消除原生灰白标题栏，实现 Netflix 风格单层透明悬浮顶栏、全幅 Hero、多分类 Rail、桌面 Hover 交互，同时保留并升级独立沉浸式详情页。
- 修复首页/分类无图问题，保障 HTTP/防盗链图床兼容。
- 实现独立原生 macOS 播放窗口（单窗复用），支持窗口置顶悬浮与独立全屏，彻底消除退出播放后的声音与资源泄漏。

**Non-Goals:**
- 不做多播放窗口并行同时发声（明确采用单播放窗复用）。
- 不引入第三方多窗口插件（如 `desktop_multi_window`），避免与 `media_kit_video` 原生纹理插件注册产生版本冲突。
- 不改变详情页为居中弹窗（用户明确要求保留独立沉浸详情页）。
- 暂不适配 Android TV / Windows / Linux 平台。

## Decisions

### Decision 1: 使用自研轻量 Swift `PlayerWindowManager` 实现独立原生播放窗口
- **方案**：在 `macos/Runner/PlayerWindowManager.swift` 中管理单个可复用的 `NSWindow`（样式 `.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView`，`titlebarAppearsTransparent = true`，`titleVisibility = .hidden`，纯黑背景，默认 16:9 `1120×630`），内部挂载独立的 `FlutterViewController` 并执行 `RegisterGeneratedPlugins(registry: playerVC)`。
- **入口区分**：通过 `FlutterDartProject.dartEntrypointArguments = ["--window=player"]` 在 `lib/main.dart` 的 `main(List<String> args)` 中区分主窗口与播放窗口入口，播放窗口仅加载 `PlayerWindowApp`（轻量且不重复初始化首页聚合请求）。
- **跨窗通信**：主窗口与原生层通过 `MethodChannel("com.v8tv.app/player_window")` 通信：
  - 主窗 → 原生：`openPlayer(payloadJson)`（若播放窗已存在则直接通过播放窗 Channel 推送 `loadMedia(payloadJson)` 并 `makeKeyAndOrderFront`；否则新建窗口并在就绪后派发）。
  - 播放窗 → 原生：`closeWindow`、`setAlwaysOnTop(bool)`、`toggleFullscreen`、`saveProgress(key, position)`（或直接写入共享 `SharedPreferences` 并通知主窗刷新）。
- **替代方案**：
  - *方案 B（应用内右下角 Mini-Player）*：无法拖出主窗口到副屏或独立全屏，用户明确选择了方案 A。
  - *第三方 `desktop_multi_window` 插件*：与 Flutter 3.35 + `media_kit_video` 插件注册及窗口关闭回调存在较多已知兼容坑，维护成本高于约 120 行原生 Swift。

### Decision 2: 彻底根治退出残音的双保险生命周期
- **Dart 层**：
  - 在 `PlayerPage` 的 `didChangeDependencies()`（或构造函数传入）缓存 `PlaybackStore` 引用，**禁止在 `dispose()` 中调用 `context.read()`**。
  - 将 `_pc` 的 4 个 `StreamSubscription` 全部收入列表，在停止与 `dispose()` 中统一 `cancel()`。
  - 封装幂等的 `_shutdownPlayer()` 方法：取消订阅 → `await _pc.player.stop()` → 落盘进度 → `await _pc.dispose()`。点击返回/关闭或收到原生 `willClose` 通知时先执行 `_shutdownPlayer()`。
- **原生 Swift 层**：
  - `NSWindowDelegate.windowShouldClose` / `windowWillClose` 拦截关闭事件：若由系统红叉触发，通知 Dart 执行停播释放，并在窗口关闭后显式将 `window.contentViewController = nil` 与释放 `playerWindow` / `playerViewController` 引用，确保整个次级 Flutter Engine 与 `libmpv` 实例被彻底销毁。

### Decision 3: 无标题栏沉浸式主窗口与单层悬浮顶栏
- **原生配置**：修改 `macos/Runner/MainFlutterWindow.swift`，添加 `styleMask.insert(.fullSizeContentView)`、`titlebarAppearsTransparent = true`、`titleVisibility = .hidden`、`isMovableByWindowBackground = false`（避免误拖卡片），并设置深色窗口背景 `NSColor(red: 0x0A/255, green: 0x0A/255, blue: 0x0A/255, alpha: 1)` 防止启动闪白。
- **窗口拖拽与交通灯安全区**：顶部悬浮导航栏左侧预留 `78px` 交通灯安全区；在原生层提供 `startDrag` MethodChannel（调用 `window.performDrag(with: NSApp.currentEvent)`）或使用自定义无障碍拖拽区域，保证点击顶栏空白处可平滑拖动窗口、双击最大化。
- **单层顶栏架构**：
  - 移除 `CategoryPage`、`SearchPage`、`SettingsPage` 的独立 `AppBar`。
  - `MainShell` 使用 `Stack` 将 `_TopNav` 悬浮在内容区上方：首页滚动偏移 `scrollOffset == 0` 时呈顶部暗色渐变透明；滚动后平滑过渡到不透明深黑 `#141414`；其他页面固定深黑顶栏并在内容顶部加 `paddingTop: 64`。
  - 搜索改为顶栏右侧可展开搜索框或直达搜索视图，设置改为顶栏右侧齿轮图标。
- **首页结构与 Hover**：
  - Hero 区域高度提升至视口约 62%（最小 460px、最大 620px），配左侧暗角 + 底部无缝融入背景渐变，提供「立即播放」和「更多信息」双按钮。
  - 下方横向 Rail 增加按影片类型（如热门电影、热播剧集、动漫/综艺、近期更新）分组展示，每行增加 Hover 显现的左右翻页箭头。
  - `VideoCard` / `PosterCard` 增加 `MouseRegion` Hover 状态，实现 `AnimatedScale(1.06)` + 高亮阴影反馈。
- **独立沉浸详情页**：保留 `DetailPage` 为独立路由页，顶部左移避开交通灯放置返回按钮，并将线路 `ChoiceChip` 与选集网格直接内联渲染在详情页正文下方，点击任意集数直接调用 `PlayerWindowService.open(...)`。

### Decision 4: 海报加载修复（`ac=videolist` + ATS + 请求头）
- **API 切换**：`MaccmsClient.getList()` 将查询参数 `'ac': 'list'` 改为 `'ac': 'videolist'`；`getCategories()` 仍保留 `'ac': 'list'` 以解析 `class` 分类树。
- **图片兼容**：
  - `macos/Runner/Info.plist` 增加 `NSAppTransportSecurity` → `NSAllowsArbitraryLoads = true`，兼容仍使用 `http://` 的采集站接口与海报图床。
  - 统一封装 `V8PosterImage` 组件包装 `CachedNetworkImage`，内置空 URL 提前短路处理与标准浏览器 `User-Agent` `httpHeaders`，避免空地址抛错和防盗链 403。

### Decision 5: V8TV 品牌重塑与自定义桌面图标
- **品牌配置**：更新 `macos/Runner/Configs/AppInfo.xcconfig`（`PRODUCT_NAME = V8TV`、`PRODUCT_BUNDLE_IDENTIFIER = com.v8tv.app`、`PRODUCT_COPYRIGHT = Copyright © 2026 V8TV. All rights reserved.`），同步更新 `MainMenu.xib`、Dart UI 文案及 `scripts/release.sh`。
- **自定义图标**：生成高分辨率 `1024×1024` V8TV 暗黑电影感主图标（深黑圆角底 + Netflix 红 `#E50914` 粗体几何 **V8** / **V8TV** 标志），并通过 `sips` 等工具生成完整 7 档位 PNG 替换 `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_*.png`。

## Risks / Trade-offs

- **[Risk] 次级 `FlutterViewController` 的插件初始化与 `media_kit` 多引擎兼容** → Mitigation：播放窗口只实例化 `media_kit` 的 `Player`，主窗口不再实例化任何 `Player`，全进程始终只有一个活跃的 `libmpv` 实例；同时在开发阶段通过 `flutter run -d macos` 实测首次开窗、复用切集、置顶、全屏、红叉关闭与再次开窗 5 个场景。
- **[Risk] 更换 `PRODUCT_BUNDLE_IDENTIFIER` 导致旧沙盒配置丢失** → Mitigation：当前尚在开发迭代期，属预期内的破坏性变更（已在 proposal 标明 **BREAKING**）；内置默认源清单会自动重新加载。
- **[Risk] 部分采集站对 `ac=videolist` 响应体较大、耗时略高于 `ac=list`** → Mitigation：`SourceAggregator` 已有并发窗口与单源 10s 超时容错，且 `ac=videolist` 与现有 `search()` 相同，经 `curl` 实测默认高优源响应正常。
- **[Risk] 无标题栏后系统红叉触发的异步停播可能存在竞态** → Mitigation：在 `windowShouldClose` 中先隐藏窗口（`orderOut`）阻断视觉延迟、派发停播指令并设定短超时（如 300ms）后强制释放 `FlutterViewController` 与 `NSWindow`，兼顾零卡顿与零残音。

## Migration Plan

1. 保持当前 `goosefish` 工作树已同步至 `main`（`4a04f4a`）。
2. 按 `tasks.md` 分阶段实施：先修数据层（无图）与品牌/图标 → 再改主窗口无标题栏与 Netflix UI → 再实现独立原生播放窗口与零残音生命周期 → 最后更新测试与 `scripts/release.sh`。
3. 在 macOS 真机运行 `flutter analyze`、`flutter test` 及 `flutter run -d macos` 全链路手动验收后合并回 `main`。
