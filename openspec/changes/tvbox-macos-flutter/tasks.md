## 1. 工程初始化

- [x] 1.1 `flutter create` 生成 macOS 优先的工程（org 如 `com.donggua.tvbox`），仅保留 `macos/` 平台；提交 git
- [x] 1.2 `pubspec.yaml` 加入依赖：`dio`、`provider`、`shared_preferences`、`cached_network_image`、`media_kit`、`media_kit_video`、`media_kit_libs_macos_video`、`m3u8`；锁定版本并 `flutter pub get`
- [x] 1.3 macOS 工程配置：`macos/Runner/*.entitlements` 开启 `com.apple.security.network.client`（网络请求）+ `com.apple.security.network.server`（如需要）；Debug 下允许非沙盒（或按需）
- [x] 1.4 创建目录骨架：`lib/models/`、`lib/data/`、`lib/services/`、`lib/ui/`（含 home/category/detail/player/settings/widgets）、`lib/theme/`、`lib/state/`
- [x] 1.5 定义统一数据模型：`Source`、`Category`、`VideoItem`、`PlaySource`、`Episode`、`VideoDetail`

## 2. 数据层：Maccms 接入

- [x] 2.1 实现 `MaccmsClient`：`dio` 实例 + 超时/UA/重试；请求 `?ac=list`（分页/分类 `t=`）、`?ac=detail&ids=`、`?ac=videolist&wd=`
- [x] 2.2 实现响应解析：`class` 树、`list` 字段映射为 `VideoItem`（含海报/类型/更新状态/评分）
- [x] 2.3 实现 `vod_play_url` 解析器：`$$$` 分线路、`#` 分集、`名称$URL`；识别直链类型 `.m3u8/.mp4/.webm/...`
- [x] 2.4 实现编码容错：按需探测 `utf8`/`latin1`，解析失败跳过该源
- [x] 2.5 实现错误归一化：Timeout / Connection / 5xx / 403 / 解析失败 → 可读错误类型；`dio` interceptor 记录日志

## 3. 数据层：多源聚合、去重、缓存

- [x] 3.1 实现 `SourceAggregator`：并发请求多个已启用源（限并发、单源超时），合并结果
- [x] 3.2 实现标题归一化 + 去重（去空白/大小写/常见后缀），保留高优先级 + 字段更全者
- [x] 3.3 实现 `ConfigService`：`shared_preferences` 读写源配置（默认 26 源，首启写入；用户改动优先）
- [x] 3.4 实现内存 LRU 缓存（分类/列表/详情），TTL 与容量可配

## 4. 状态管理

- [x] 4.1 实现 `AppState`（ChangeNotifier）：源配置、当前分类、聚合结果、加载/错误状态
- [x] 4.2 实现 `PlaybackStore`：播放进度读写（5s 节流）、「继续播放」查询、播完清除
- [x] 4.3 通过 `provider` 注入根 State，接入 `MaterialApp`

## 5. 播放层

- [x] 5.1 初始化 `media_kit`（`MediaKit.ensureInitialized()`），封装 `PlayerController`（`Player` + `VideoController`）
- [x] 5.2 实现 `PlayUrlResolver`：对直链直接播放；对非直链做 HTTP 探测/正则提取 m3u8（解析失败返回可读错误）
- [x] 5.3 实现播放页控件：播放/暂停、进度条（可拖拽）、音量、倍速、全屏、画中画、返回、选集/线路抽屉
- [x] 5.4 实现快捷键：空格、方向键（±10s）、F 全屏、Esc

## 6. UI：Netflix 风格

- [x] 6.1 主题：暗色 `ThemeData`、配色 token（黑底 + 高亮红/白）、字体层级；统一 `TVBoxColors`
- [x] 6.2 组件：`VideoCard`（16:9 海报 + 标题 + 角标）、`PosterCard`、`SectionRow`（标题 + 横向列表）、`FocusableCard`（焦点高亮）
- [x] 6.3 首页：Hero `PageView` 轮播（自动播放 + 渐变遮罩 + 播放按钮）+ 多行（分类/来源分组），加载失败行显示重试
- [x] 6.4 分类页：分类/子分类 Tab + 视频网格 + 无限滚动分页 + 空状态
- [x] 6.5 搜索页：输入框 + 历史 + 结果网格 + 空结果/错误重试
- [x] 6.6 详情页：背景海报模糊 + 元数据 + 简介 + 线路/选集切换 + 播放按钮
- [x] 6.7 顶部导航：Logo + 首页/分类/搜索/设置；设置页含源管理（启用/排序/增删/测试）
- [x] 6.8 焦点导航：`FocusTraversalGroup` 统一方向键/Esc/回车，macOS 桌面键盘可完整操作

## 7. 联调与验证

- [x] 7.1 端到端跑通：启动 → 首页加载真实源 → 进分类 → 搜索 → 详情 → 播放真实 m3u8
- [x] 7.2 验证多源容错：临时禁用主源，确认自动走备源；单源失败不崩溃
- [x] 7.3 验证进度记忆：播放后退出重进，提示继续播放
- [x] 7.4 验证键盘导航全程可用；`flutter run -d macos` 无报错
- [x] 7.5 冒烟测试全部 26 源连通性，标记失效源；README 说明如何添加/测试源

## 8. 收尾

- [x] 8.1 代码整理：格式化（`dart format`）、`flutter analyze` 无 error、移除调试日志
- [x] 8.2 提交 git；撰写简短 README（技术栈、运行方式、源清单来源）
