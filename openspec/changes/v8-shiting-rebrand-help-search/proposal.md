## Why

产品正式定名为 **「V8 视听」**，需要同步更新界面 Logo、全套 macOS 圆角桌面图标与系统菜单栏名称（同时保留 `com.v8tv.app` Bundle ID 以无损继承已有本地索引、收藏、追剧与下载数据）。同时，作为正式桌面软件，需要补充清晰的帮助文档、快捷键速查、动态版本号、版权说明与作者署名（Simon）；搜索页现有 3 维筛选粒度仍偏粗，需要扩充为包含频道、细分题材（含伦理、成人等）、地区、年份、状态/画质、评分、语言及排序的完整多维检索体验。

## What Changes

- **品牌升级为「V8 视听」与新桌面图标**：
  - 顶栏字标更新为 **`V8`**（经典红）+ **`视听`**（锐利白），同步更新窗口标题、独立播放窗口标题、macOS 菜单栏（`MainMenu.xib`）、`Info.plist`（`CFBundleDisplayName = V8 视听`）与 `scripts/release.sh` 卷标文案。
  - 保留 `PRODUCT_BUNDLE_IDENTIFIER = com.v8tv.app`，确保升级后用户本地 SQLite 数据、收藏、追剧与离线下载零丢失。
  - 重新设计并生成符合 macOS HIG 圆角透明边距规范的 **「V8 视听」** 7 档位 AppIcon（16px–1024px）。
- **新增帮助信息、版本号、版权说明与作者（Simon）**：
  - 显式引入 `package_info_plus` 动态读取打包版本号（`version + buildNumber`）。
  - 顶栏右侧新增「帮助与关于（`?`）」入口，并在设置页提供快捷入口；弹窗/页面完整展示「V8 视听」标识、动态版本号、**作者：Simon**、`Copyright © 2026 Simon. All rights reserved.` 版权与免责声明，以及播放快捷键与核心功能使用指南。
- **搜索多维检索与过滤全面扩充**：
  - 扩充 `SearchFilter` 为 **6 维标签 + 语言 + 排序**：
    - **频道**：全部、电影、剧集、综艺、动漫、短剧、纪录片、体育
    - **题材**：全部、剧情、动作、喜剧、爱情、科幻、悬疑、恐怖、古装、都市、战争、伦理、成人
    - **地区**：全部、中国大陆、中国香港、中国台湾、美国、日本、韩国、英国、泰国、法国、其他
    - **年份**：全部、2026、2025、2024、2023、2022、2020年代、2010年代、更早
    - **状态**：全部、已完结/全集、连载更新中、高清HD/4K、中字/国语
    - **评分**：全部、9.0+、8.0+、7.0+
    - **排序**：最新更新、评分最高、上映年份
  - 本地 SQLite `videos` 表无损升级至 v2（自动 `ALTER TABLE` 补充 `actor`、`director`、`lang` 列），本地索引搜索支持按片名、主演、导演、类型、地区、语言毫秒级匹配。

## Capabilities

### New Capabilities

- `v8tv-help-about`: 软件帮助指南、播放快捷键速查、动态版本号展示、作者（Simon）与版权声明。

### Modified Capabilities

- `v8tv-branding`: 应用显示品牌由「V8TV」升级为「V8 视听」，配套全新「V8 视听」圆角桌面图标与系统显示名称（保留 `com.v8tv.app` Bundle ID）。
- `v8tv-faceted-search`: 搜索筛选由 3 维扩充为频道、题材（含伦理、成人）、地区、年份、状态、评分与排序，并支持本地按主演/导演/语言检索。

## Impact

- **依赖**：`pubspec.yaml` 显式声明 `package_info_plus`（已在现有 `pubspec.lock` 中，零新增原生冲突）。
- **代码**：`lib/models/models.dart`、`lib/services/catalog_db.dart`、`lib/ui/main_shell.dart`、`lib/ui/category/search_page.dart`、`lib/ui/settings/settings_page.dart`、`lib/main.dart`，新增 `lib/ui/widgets/about_help_dialog.dart`。
- **macOS 资源与配置**：`macos/Runner/Info.plist`、`macos/Runner/Base.lproj/MainMenu.xib`、`macos/Runner/Configs/AppInfo.xcconfig`、`macos/Runner/PlayerWindowManager.swift`、`macos/Runner/Assets.xcassets/AppIcon.appiconset/*`、`scripts/release.sh`。
