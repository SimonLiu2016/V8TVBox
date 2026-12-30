# 冬瓜TV（TVBox）

基于 Flutter 的跨平台 TVBox 客户端，**优先支持 macOS 桌面版**，Android / Android TV 版待 macOS 稳定后再扩展。
界面参考 Netflix 风格：暗色主题、Hero 轮播、横向推荐行、海报网格、沉浸式详情与播放器。

## 技术栈

| 层 | 选型 |
| --- | --- |
| 框架 | Flutter 3.35+ / Dart 3.9（macOS 桌面，Android 后续复用） |
| 状态管理 | `provider`（`AppState`、`PlaybackStore`、`ConfigService`） |
| 网络 | `dio`（Maccms 采集接口、播放地址探测） |
| 播放内核 | `media_kit` + `media_kit_video` + `media_kit_libs_macos_video`（libmpv） |
| 本地存储 | `shared_preferences`（源配置、播放进度） |
| 图片 | `cached_network_image` |

## 功能概览

- **多源聚合**：内置 26 个可用 Maccms 采集源，并发请求 + 标题归一化去重；单源失败不影响整体，界面标注部分源失败。
- **首页**：Hero 自动轮播 + 热门推荐 / 近期更新横向行，卡片键盘焦点高亮。
- **分类页**：分类 / 子分类 Tab + 视频网格 + 无限滚动分页。
- **搜索页**：搜索框 + 搜索历史 + 聚合结果网格。
- **详情页**：背景海报 + 元数据 + 简介 + 线路 / 选集切换。
- **播放页**：播放 / 暂停、拖拽进度条、音量、倍速、全屏、伪画中画（keep-open）、线路切换、选集抽屉；支持「继续播放」（5 秒节流记忆进度，播完清除）。
- **快捷键**：播放页 `空格` 播放/暂停、`←/→` 快退/快进 10 秒、`F` 全屏、`Esc` 退出全屏/返回；列表页方向键移动焦点、`回车` 确认、`Esc` 返回上一页。
- **设置页**：源管理（启用/禁用、上移/下移排序、添加、删除、连通性测试）。

## 运行方式

前置：Flutter 3.35+，Xcode 命令行工具（macOS）。

```bash
# 拉取依赖
flutter pub get

# 调试运行（macOS）
flutter run -d macos

# 构建 Release
flutter build macos --release
# 产物：build/macos/Build/Products/Release/tvbox.app
```

测试与自检：

```bash
flutter test                 # 单元测试（模型解析、聚合容错、进度记忆）
flutter analyze              # 静态检查
dart run tool/e2e_check.dart # 真实源数据层端到端自检（分类/聚合/搜索/详情/m3u8 探测）
```

## 视频源说明

- 默认源清单来源于仓库内文档 `dongguaTV-视频源清单.md`（原始来源：<https://github.com/Minerchu/dongguaTV/blob/main/sources.json>）。
- 清单中 **26 个可用源**已内置并默认启用（`lib/config/default_sources.dart`）；6 个已失效源不收录；1 个存疑源（`p2100` 飘零资源）默认禁用。首次启动写入 `shared_preferences`，之后以用户修改为准。
- 播放地址解析：直链（`.m3u8`/`.mp4` 等）直接播放；分享页 / 播放页地址通过 HTTP 探测并提取 m3u8/mp4 地址（兼容相对路径与常见 `const url = ...` 写法）。

### 网络连通性说明（2026-12-30 本机冒烟测试）

在本机网络环境下对 26 个默认源逐个探活，仅 **9 个**可直连，其余 **18 个**因 DNS 被劫持/污染（解析到 sinkhole 地址）或目标站关闭而超时失败：

- 可直连（9）：非凡资源 `ffzy`、最大资源 `zuid`、无尽资源 `wujin`、金鹰资源 `jinyingzy`、虎牙资源 `huyaapi`、光速资源 `guangsuapi`、豪华资源 `hhzyapi`、360资源 `zy360`、爱奇艺 `aqyzy`
- 当前不可达（18）：`bfzy`、`jisu`、`lzi`、`rycj`、`subocaiji`、`ckzy`、`hongniuzy`、`xinlangaa`、`ukuapi`、`1080zyk`、`dyttzy`、`tyyszy`、`maotaizy`、`mdzy`、`yinghua`、`ikun`、`yzzy`、`p2100`（返回非 JSON 的 “closed”）

不可达属于网络侧问题而非代码缺陷，代码对失败源已做容错（自动跳过并计数）。在可正常访问这些站点的网络下，可用**设置页**逐个点击测试图标确认；或在命令行执行 `dart run tool/e2e_check.dart` 复测。

### 如何添加 / 测试源

1. 打开顶部导航「设置」。
2. **添加**：点击「添加」，填入名称与 Maccms 接口地址（如 `https://api.example.com/api.php/provide/vod`）保存。
3. **测试**：点击某源右侧的播放图标，会请求源接口并显示 ✅/❌ 及耗时。
4. **启用/禁用**：左侧开关；**排序**：上下箭头（优先级越小越靠前，用于决定去重时保留哪个源的字段）。
5. **删除**：右侧垃圾桶图标。

## 目录结构

```
lib/
  main.dart              # 入口：初始化 media_kit、状态注入、MaterialApp
  config/                # 默认视频源
  models/                # Source / Category / VideoItem / VideoDetail / PlaySource / Episode
  data/                  # MaccmsClient（请求/解析/错误归一化）、TVBoxError
  services/              # SourceAggregator、PlayUrlResolver、PlayerController、ConfigService、LRU 缓存
  state/                 # AppState、PlaybackStore
  theme/                 # 暗色主题与配色 token
  ui/
    main_shell.dart      # 顶部导航 + IndexedStack
    home/ category/ detail/ player/ settings/ widgets/
tool/                    # e2e_check.dart 数据层端到端自检
test/                    # 单元测试
openspec/                # OpenSpec 提案与规格（tvbox-macos-flutter）
```

## 后续计划

- macOS 稳定后扩展 Android / Android TV（遥控方向键、Leanback 启动器）。
- 解码策略（硬解/软解切换）、字幕加载等播放增强。
