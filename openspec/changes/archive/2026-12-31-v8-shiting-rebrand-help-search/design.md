## Context

本变更在已归档发布至 `main` 的 `v1.0.2+4` 基础上实施 3 项产品升级（动机见 `proposal.md`）：品牌正式定名 **「V8 视听」**、新增 **帮助与关于（作者：Simon / 动态版本号 / 版权声明）**、以及扩充搜索多维度筛选（新增频道、题材含伦理与成人、状态/画质、评分、排序与主演/导演本地索引）。

## Goals / Non-Goals

**Goals:**
- 品牌与图标平滑切换为「V8 视听」，同时 100% 保留 `com.v8tv.app` 沙盒路径与既有本地数据。
- 提供专业、清晰、暗色 Netflix 风格的「帮助与关于」弹窗，版本号自动与 `pubspec.yaml` 同步。
- 搜索页具备 6 维标签 + 排序 + 主演/导演/语言本地检索，且 SQLite v1→v2 迁移零数据丢失。

**Non-Goals:**
- 不更改 `PRODUCT_BUNDLE_IDENTIFIER`（避免沙盒容器切换导致本地数据库与下载丢失）。
- 不更改底层可执行文件名为含空格中文（避免影响 macOS 脚本与签名稳定性；通过 `CFBundleDisplayName = V8 视听` 与 `MainMenu.xib` 实现系统级中文品牌展示）。

## Decisions

### Decision 1: 品牌名与无损数据兼容
- `macos/Runner/Info.plist` 增加 `<key>CFBundleDisplayName</key><string>V8 视听</string>`；`MainMenu.xib` 与 `AppInfo.xcconfig` 版权更新为 `V8 视听` / `Copyright © 2026 Simon. All rights reserved.`；Flutter 顶栏字标为 `V8`（`#E50914`）+ `视听`（`#FFFFFF`）。
- 图标通过 `image-generator` 生成全新的「V8 视听」暗黑影院质感主图，再用 Python Pillow 裁切为 Apple macOS HIG 规范的 `1024×1024` 透明边距 + `824×824` 超椭圆圆角 + 柔和投影全套 7 尺寸 RGBA PNG。

### Decision 2: 「帮助与关于」弹窗 (`AboutHelpDialog`)
- 使用 `package_info_plus` 的 `PackageInfo.fromPlatform()` 动态获取 `version` 和 `buildNumber`（测试环境异常时优雅兜底）。
- 弹窗分为两个清晰区域：顶部品牌名片（V8 视听字标、版本号、`作者：Simon`、`Copyright © 2026 Simon. All rights reserved.`）+ 下方分栏/滚动内容（快捷键速查表 + 核心功能说明 + 免责声明）。

### Decision 3: SQLite v2 无损迁移与 6 维+排序搜索
- `CatalogDb` 数据库版本号从 `1` 升至 `2`：
  - `onUpgrade` 执行 `ALTER TABLE videos ADD COLUMN actor TEXT NOT NULL DEFAULT ''`、`director TEXT NOT NULL DEFAULT ''`、`lang TEXT NOT NULL DEFAULT ''`。
  - `VideoItem` 增加 `actor`、`director`、`lang` 字段（`fromListJson` 从 `vod_actor`、`vod_director`、`vod_lang` 解析，`ac=videolist` 接口已天然返回这些字段）。
- `SearchFilter` 扩充为：
  - `categoryGroup`: `'' | movie | drama | variety | anime | short | doc | sports`
  - `genre`: `'' | 剧情 | 动作 | 喜剧 | 爱情 | 科幻 | 悬疑 | 恐怖 | 古装 | 都市 | 战争 | 伦理 | 成人`（其中 `伦理` 匹配 `伦理|情色`，`成人` 匹配 `成人|福利|伦理|写真|里番`，`爱情` 匹配 `爱情|恋爱|言情`，`恐怖` 匹配 `恐怖|惊悚|丧尸`，`悬疑` 匹配 `悬疑|犯罪|推理`，`古装` 匹配 `古装|仙侠|武侠`）
  - `area`: `'' | 中国大陆 | 中国香港 | 中国台湾 | 美国 | 日本 | 韩国 | 英国 | 泰国 | 法国 | 其他`
  - `year`: `'' | 2026 | 2025 | 2024 | 2023 | 2022 | 2020s | 2010s | earlier`
  - `status`: `'' | completed | ongoing | hd | cn`（匹配 `remarks`）
  - `minRating`: `0.0 | 9.0 | 8.0 | 7.0`
  - `sortBy`: `'latest' | 'rating' | 'year'`
- `CatalogDb.searchLocal` 的关键词条件同时匹配 `title`、`normalized_title`、`type_name`、`area`、`actor`、`director`、`lang`，所有过滤与排序均在 SQL 层完成，继续保持毫秒级响应。

## Risks / Trade-offs

- **[Risk] 既有已缓存记录的 `actor`/`director`/`lang` 列在刚升级到 v2 时为空字符串** → Mitigation：后台 `CatalogCrawler` 下次增量同步时 `INSERT OR REPLACE` 会自动补齐这些字段；且现有基于 `type_name`/`area`/`year`/`remarks`/`rating` 的 6 维筛选在升级后**立即**对全部存量数据生效。
