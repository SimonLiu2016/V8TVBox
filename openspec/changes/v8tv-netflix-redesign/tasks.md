## 1. 海报与缩略图加载修复

- [x] 1.1 修改 `lib/data/maccms_client.dart` 中 `getList()` 请求参数为 `ac=videolist`（保持 `getCategories()` 使用 `ac=list` 获取分类树）
- [x] 1.2 在 `macos/Runner/Info.plist` 添加 `NSAppTransportSecurity`（`NSAllowsArbitraryLoads = true`），兼容 `http://` 协议图床与采集源
- [x] 1.3 封装统一海报图片组件 `V8PosterImage`（包装 `CachedNetworkImage`，支持空 URL 短路、标准浏览器 `User-Agent` 请求头与统一暗色占位），替换首页 Hero、卡片与详情页图片调用

## 2. V8TV 品牌更名与自定义桌面图标

- [x] 2.1 更新 `macos/Runner/Configs/AppInfo.xcconfig`（`PRODUCT_NAME = V8TV`、`PRODUCT_BUNDLE_IDENTIFIER = com.v8tv.app`、`PRODUCT_COPYRIGHT`）及 `macos/Runner/Base.lproj/MainMenu.xib`
- [x] 2.2 替换 `lib/main.dart`、`lib/ui/main_shell.dart` 及其他 UI 文件中的「冬瓜TV」文案为「V8TV」风格字标
- [x] 2.3 生成自定义 V8TV 暗黑电影感桌面图标并切片替换 `macos/Runner/Assets.xcassets/AppIcon.appiconset/` 下全部 7 个尺寸（16/32/64/128/256/512/1024）
- [x] 2.4 更新 `scripts/release.sh` 与 `README.md` 中的应用名称、Bundle ID 与 DMG 产物命名

## 3. 无标题栏沉浸式主窗口与 Netflix 风格 UI

- [x] 3.1 修改 `macos/Runner/MainFlutterWindow.swift` 启用 `.fullSizeContentView`、`titlebarAppearsTransparent = true`、`titleVisibility = .hidden`、暗色窗口背景及窗口拖拽/双击最大化桥接通道
- [x] 3.2 重构 `lib/ui/main_shell.dart` 为单层透明悬浮顶栏（左侧留出交通灯安全区、顶部空白区可拖拽窗口、首页随滚动平滑渐变深黑、右侧整合搜索与设置入口），移除 `CategoryPage`/`SearchPage`/`SettingsPage` 的重复 `AppBar`
- [x] 3.3 升级 `lib/ui/home/home_page.dart`、`lib/ui/widgets/section_row.dart` 与 `lib/ui/widgets/cards.dart`：高占比全幅 Hero（暗角与底部融合渐变、双操作按钮）、多分类横向 Rail 与左右翻页按钮、卡片鼠标 Hover 浮起微放大动效
- [x] 3.4 优化独立沉浸式详情页 `lib/ui/detail/detail_page.dart`：适配无标题栏顶部安全区与返回键，将线路切换与选集网格直接内联展示在页面正文内

## 4. 独立原生播放窗口与零残音生命周期

- [x] 4.1 新增 `macos/Runner/PlayerWindowManager.swift` 并在 Xcode 工程（`project.pbxproj`）注册，实现无边框纯黑独立 `NSWindow` + `FlutterViewController`、单窗复用切集置前、窗口置顶悬浮（`level = .floating`）、原生全屏与关闭销毁回调
- [x] 4.2 新增 Dart 侧播放窗口桥接服务（`lib/services/player_window_service.dart`）并在 `lib/main.dart` 支持 `--window=player` 独立播放窗口入口，将详情页与首页播放触发接入独立窗口
- [x] 4.3 重构 `lib/ui/player/player_page.dart` 与 `lib/services/playback.dart`：缓存 `PlaybackStore` 引用（禁止在 `dispose()` 调用 `context.read`）、管理并取消全部 `StreamSubscription`、实现幂等 `_shutdownPlayer()`（先 `stop()` + 落盘进度 + `dispose()` 再关窗），并将画中画按钮接入真正的窗口置顶悬浮

## 5. 测试更新与全链路验收

- [x] 5.1 更新并补充单元测试与 widget 测试（`test/`）：覆盖 `ac=videolist` 解析 `vod_pic`、`V8TV` 品牌文案、播放器退出停止与销毁逻辑
- [x] 5.2 运行 `flutter analyze` 与 `flutter test` 确保全部通过
- [x] 5.3 在 macOS 上执行 `flutter run -d macos` 手动验收全部 6 项需求（V8TV 品牌与自定义图标、无系统标题栏与 Netflix UI、首页/分类清晰出图、独立播放窗口单窗复用与主窗自由浏览、点击返回与红叉关闭零残音）
