## Why

当前视频源清单硬编码在 `lib/config/default_sources.dart` 中，存在两个核心问题：一是助理 Bot 定时扫描 GitHub 发现新源或失效源时，被迫直接修改 Dart 源码并重新编译打包；二是老用户一旦在设置页修改过源配置，`SharedPreferences` 会锁死旧列表，即便重新编译也不会合并新源。需要将数据源从源码中解耦为外置 `sources.json` 配置文件与远程订阅 URL，实现免编译热更新。

## What Changes

- **仓库根目录标准 `sources.json`（含最新全量源）**：
  - 在仓库根新增标准格式的 `sources.json`（基于最新 `视频源清单.md` 收录全部已验证可用源），并在 `pubspec.yaml` 中注册为内置兜底 asset。
  - 保留 `DefaultSources` 作为轻量兜底，优先由 `sources.json` 加载，助理 Bot 今后只需更新 `sources.json`，无需触碰任何 Dart 代码。
- **本机外置配置文件（Bot 直写秒生效）**：
  - 应用将数据目录内的 `ApplicationSupport/com.v8en.tv/V8TV/sources.json` 作为外置权威源配置文件：首次启动自动从内置 `sources.json`（及既有 `SharedPreferences` 用户偏好）初始化该文件；每次启动或手动点击刷新时自动读取并热加载，Bot 直接写入该 JSON 文件即可免编译生效。
- **远程订阅 URL 热更新 + 智能合并**：
  - 内置默认远程订阅 URL（指向 `https://raw.githubusercontent.com/SimonLiu2016/V8TVBox/main/sources.json`，可在设置页修改或留空关闭）。
  - 启动空闲或用户点击「立即同步订阅源」时拉取远程 JSON 并与本地源执行**智能合并**：新增源自动追加并启用；已有源更新 `name`/`api`/`remark`，同时**严格保留用户手动设置的 `enabled` 开关、自定义排序及手工添加的私有源**。
- **设置页源配置管理增强**：
  - 在设置页新增「外置源配置与远程订阅」卡片：展示远程订阅 URL（支持编辑与一键同步，反馈新增/更新数量）、展示本机 `sources.json` 路径（支持一键复制路径给 Bot、重新加载本地文件）。

## Capabilities

### New Capabilities

- `v8tv-external-sources`: 外置 `sources.json` 源配置存储、远程订阅 URL 自动/手动热更新、无损智能合并策略与设置页订阅管理。

### Modified Capabilities

<!-- 不修改既有主规格，以新增独立能力 v8tv-external-sources 承接外置配置与热更新 -->

## Impact

- **新增资源与服务**：仓库根目录 `sources.json`（同步声明到 `pubspec.yaml` assets）、新增 `lib/services/source_sync_service.dart`（负责本地 `sources.json` 读写、远程订阅拉取与智能合并）。
- **代码调整**：`lib/services/config_service.dart`、`lib/state/app_state.dart`、`lib/ui/settings/settings_page.dart`。
- **Bot 协作**：后续助理 Bot 更新数据源只需更新仓库 `sources.json`（并 `git push`）或直接写本机 `V8TV/sources.json`，彻底告别改 Dart 代码和重新编译。
