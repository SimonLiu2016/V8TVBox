## Purpose

统一应用品牌标识为「V8视听」，包括界面显示名称、macOS 系统菜单栏与包标识（`com.v8en.tv`）、`/Applications/V8视听.app` 部署命名、旧容器本地数据无损迁移，以及符合 macOS HIG 规范的自定义圆角桌面应用图标。

## Requirements

### Requirement: 全局品牌名称统一为 V8TV

应用的所有用户可见位置（顶部导航字标、主窗口与独立播放窗口标题、macOS 系统菜单栏、`CFBundleDisplayName`、`/Applications/V8视听.app` 应用包及发布产物卷标）SHALL 使用「V8视听」品牌标识；Bundle ID SHALL 升级为 `com.v8en.tv`，并在本地部署时自动将既有 `com.v8tv.app` 沙盒内的本地数据库、海报缓存、离线下载与偏好配置无损迁移至新容器，同时清理旧 `/Applications/V8TV.app` 并刷新 macOS LaunchServices/Dock 图标缓存。

#### Scenario: 启动后查看界面与系统菜单栏
- **WHEN** 用户启动 macOS 应用
- **THEN** 主窗口左上角显示「V8视听」品牌字标
- **AND** macOS 顶部系统菜单栏、Launchpad 与程序坞均显示「V8视听」

#### Scenario: 升级后保留既有本地数据
- **WHEN** 用户从旧版 V8TV 升级替换为「V8视听」
- **THEN** 原有本地 SQLite 索引、收藏、追剧、隐藏剧与已下载视频保持完整可用

#### Scenario: 执行打包发布脚本
- **WHEN** 维护者运行发布脚本打包 macOS 安装包
- **THEN** 生成的 DMG 卷标与应用包以「V8视听」标识，脚本输出中不包含「冬瓜TV」

### Requirement: 自定义 V8TV 桌面应用图标

应用 SHALL 提供自定义设计的「V8视听」桌面应用图标，严格遵循 macOS HIG 圆角超椭圆与透明外边距规范，覆盖 `AppIcon` 所需的全部 7 个尺寸（16px 至 1024px）。

#### Scenario: 在 Dock、Finder 与应用程序切换器中查看图标
- **WHEN** 应用处于运行状态或在 Finder 中查看 `.app` 包
- **THEN** Dock、Finder 和 `Cmd+Tab` 切换器均显示自定义「V8视听」圆角图标（深黑底 + 红色 V8 + 银白视听字标）
- **AND** 视觉大小与相邻原生 macOS 图标一致，无直角放大或模糊
