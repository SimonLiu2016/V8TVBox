## Purpose

统一应用品牌标识为 V8TV，包括界面显示名称、macOS 系统菜单栏与包标识、发布脚本命名以及自定义全尺寸 macOS 桌面应用图标，彻底移除遗留的「冬瓜TV」和 Flutter 默认图标。

## ADDED Requirements

### Requirement: 全局品牌名称统一为 V8TV

应用的所有用户可见位置（顶部导航字标、窗口元数据、macOS 系统菜单栏、应用包名称及发布产物）SHALL 使用「V8TV」品牌标识，不再出现「冬瓜TV」字样。

#### Scenario: 启动后查看界面与系统菜单栏
- **WHEN** 用户启动 macOS 应用
- **THEN** 主窗口左上角显示「V8TV」品牌字标
- **AND** macOS 顶部系统菜单栏显示应用名为 `V8TV`

#### Scenario: 执行打包发布脚本
- **WHEN** 维护者运行发布脚本打包 macOS 安装包
- **THEN** 生成的应用包与 DMG 产物以 `V8TV` 命名，脚本输出中不包含「冬瓜TV」

### Requirement: 自定义 V8TV 桌面应用图标

应用 SHALL 提供自定义设计的 V8TV 桌面应用图标，覆盖 macOS `AppIcon` 所需的全部尺寸（16px 至 1024px），替代 Flutter 默认图标。

#### Scenario: 在 Dock、Finder 与应用程序切换器中查看图标
- **WHEN** 应用处于运行状态或在 Finder 中查看 `.app` 包
- **THEN** Dock、Finder 和 `Cmd+Tab` 切换器均显示自定义 V8TV 图标（深色背景与红色 V8TV 视觉标识）
- **AND** 在 16px 至 1024px 各分辨率下无拉伸模糊或缺失尺寸
