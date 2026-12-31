## 1. 「V8 视听」品牌升级与新桌面图标

- [x] 1.1 生成全新「V8 视听」暗黑影院风图标主图，并按 Apple macOS HIG 规范裁切导出全套 7 尺寸圆角透明边距 RGBA PNG 替换 `macos/Runner/Assets.xcassets/AppIcon.appiconset/`
- [x] 1.2 更新 `macos/Runner/Info.plist`（添加 `CFBundleDisplayName = V8 视听`）、`macos/Runner/Configs/AppInfo.xcconfig`（Bundle ID 改为 `com.v8en.tv`、版权更新为 `Simon`）、`macos/Runner/Base.lproj/MainMenu.xib`、`macos/Runner/PlayerWindowManager.swift`、`lib/main.dart`、`lib/ui/main_shell.dart` 与 `scripts/release.sh`（含 `com.v8tv.app` → `com.v8en.tv` 本地数据幂等迁移与 LaunchServices/Dock 图标缓存刷新）

## 2. 帮助信息、动态版本号与作者/版权声明

- [x] 2.1 在 `pubspec.yaml` 显式声明 `package_info_plus` 依赖
- [x] 2.2 新增 `lib/ui/widgets/about_help_dialog.dart`：展示「V8 视听」标识、动态版本号、作者 `Simon`、版权与免责声明，以及快捷键速查与核心功能使用帮助
- [x] 2.3 在 `lib/ui/main_shell.dart` 顶栏右侧与 `lib/ui/settings/settings_page.dart` 中接入「帮助与关于」入口

## 3. 搜索 6 维筛选 + 排序 + 主演/导演本地索引

- [x] 3.1 扩展 `lib/models/models.dart`：`VideoItem` 新增 `actor`/`director`/`lang` 字段及 `doc`/`sports` 频道归一化；`SearchFilter` 扩充 `genre`（含伦理、成人等）、`status`、`minRating`、`sortBy`
- [x] 3.2 升级 `lib/services/catalog_db.dart` 至 SQLite v2（`onUpgrade` 无损新增 `actor`/`director`/`lang` 列），更新 `searchLocal()` 支持 6 维过滤、排序与演员/导演/语言检索
- [x] 3.3 升级 `lib/ui/category/search_page.dart`：展示紧凑可折叠的 6 维筛选标签（频道/题材含伦理与成人/地区/年份/状态/评分）与排序条、激活条件计数徽章及一键重置

## 4. 测试、本地 Release 构建与替换应用

- [x] 4.1 补充单元测试（`test/`）：覆盖新增 `genre`（含伦理、成人）、`status`、`minRating`、`doc`/`sports` 分类匹配逻辑
- [x] 4.2 运行 `./scripts/release.sh --patch --no-push --no-release --no-changelog -y`（含 `flutter analyze` + `flutter test` + Release 构建 + 替换并启动 `/Applications/V8TV.app`）
