## Context

仓库当前为空，仅一份已验证的 Maccms 视频源清单（26 个可用源）。需要从零构建一个 Netflix 风格、macOS 优先（后续 Android TV）的影视聚合播放器。所有需求见 `specs/`，动机见 `proposal.md`。

## Goals

- 单代码库同时支持 macOS 桌面与（后续）Android TV，最大化复用。
- Netflix 式暗色 UI，键盘/遥控器可完全操作。
- 多源聚合 + 容错 + 去重，任一源失效不影响整体。
- 稳定的在线播放（m3u8/mp4/分享页解析），进度记忆。

## Non-Goals

- 不做自有后端 / 账号系统 / 会员付费。
- 不做 TMDb 刮削（源数据已足够；后续可加，见 Open Questions）。
- 不打包发布（CI、签名、公证），先本地运行验证。
- 不做在线更新、多语言、主题切换。

## Decisions

### D1：框架选 Flutter（而非 Electron / Tauri / SwiftUI / Compose Multiplatform）

- **Flutter 3.35 + Dart 3.9**：一套代码跑 macOS 与 Android TV；自带渲染引擎保证 Netflix 式 UI 一致；Dart 生态有成熟的 Maccms 解析、缓存、播放库。
- 备选：Tauri（Rust 后端，需 webview，macOS/Android TV 覆盖差、TV 焦点导航弱）；Electron（包体大、TV 支持差）；SwiftUI + Compose（需两套代码，成本翻倍）；Flutter 桌面对键盘/焦点（`FocusTraversal`）与 D-pad（Android TV 已内建）支持最好。

### D2：播放内核用 media_kit（libmpv）

- `media_kit` + `media_kit_video` + `media_kit_libs_macos_video`：macOS 用官方 libmpv 库，Android 后续用 `media_kit_libs_android_video`。
- 备选：`video_player`（原生 AVPlayer，对 HLS 与自定义 header、线路解析支持弱）；`flutter_vlc_player`（VLC 依赖重、TV 集成一般）。libmpv 对 m3u8/分享页解析、硬解、画中画支持最好，且在 macOS/Android 双端一致。

### D3：HTTP 用 dio + 超时/重试/UA

- 采集站多为老式 API，部分有 WAF/限流。用 `dio` 统一超时（默认 10s，可配）、UA 伪装（模拟浏览器）、连接重试、错误归一化（Timeout/Connection/5xx/403）。
- 解析 JSON 容忍编码：Maccms 响应可能为 UTF-8；`dio` 默认 `utf8`，必要时 `responseType: plain` + 手动 decode 以兼容 GBK 源（少数源）。

### D4：数据模型与归一化

- 统一模型：`Source`、`Category`（含子分类树）、`VideoItem`（id/title/poster/type/remarks/year/area/rating）、`VideoDetail`（元数据 + 线路 `List<PlaySource>`，每个含名称 + `List<Episode>`）、`Episode`（名称 + URL + 可直连类型）。
- 解析 `vod_play_url`：线路以 `$$$` 分隔，分集以 `#` 分隔，`名称$URL`；识别 `.m3u8/.mp4/.webm/.ogg/.mov/.avi/.mkv/.flv` 为直链，否则标记为「需解析」（交给播放层用 HTTP 探测/抓取页面提取 m3u8）。
- 去重：归一化标题（去空白/大小写/常见后缀如「第…季」「HD」「国语」），`LinkedHashMap<String, VideoItem>` 按优先级合并，保留字段更全者。

### D5：状态管理与缓存

- 用 `provider`（ChangeNotifier）做轻量全局状态（源配置、当前聚合结果、播放进度）；`shared_preferences` 存源配置与进度；内存 LRU 缓存分类/列表/详情（`simple_lru_cache` 或自实现），避免重复请求。
- 不做本地数据库（`sqflite` 可选留待后续），首版够用且简单。

### D6：UI 分层与 Netflix 风格

- 路由：`Home`（轮播 + 横向行）→ `Category`（网格 + 分页）→ `Detail`（沉浸式）→ `Player`（全屏覆盖层）。
- 轮播（Hero）用 `PageView` + 自动轮播 + 渐变遮罩 + 大字标题/「播放」按钮；行用 `ListView` horizontal + 16:9 海报卡片。
- 顶部导航：Logo + 首页/分类/搜索/设置；搜索页带历史。
- 焦点系统：`Focus` + `FocusTraversalGroup`，定义 `TVBoxFocus` 高亮描边；统一处理方向键/Esc/回车。macOS 直接可用，Android TV 后续复用。

### D7：配置与源管理

- 内置默认源清单硬编码为 Dart 常量（来源于 `dongguaTV-视频源清单.md`，26 可用源 + 可选存疑源），首启写入 `shared_preferences`；用户改动后以用户配置为准。
- 设置页：源列表（启用开关、拖拽/上下移排序、编辑、删除、添加、测试按钮）；测试通过请求 `?ac=list&pg=1` 并展示耗时/条数。

### D8：播放页体验

- 全屏覆盖层（`OverlayEntry` 或独立路由），上滑显示控制条：播放/暂停、进度条（可拖拽）、当前/总时长、音量、倍速（0.5–2.0）、画中画、选集/线路抽屉、全屏、返回。
- 快捷键：空格、方向键（±10s）、F 全屏、Esc。
- 进度记忆：播放中每 5s 写 `shared_preferences`（key = vodId 或 episode URL hash）；重新打开提示「继续播放」；播完清除。

## Risks / Trade-offs

- [采集站不稳定/限流/地域封锁] → 多源容错、超时短、失败源标记灰显、提供「切换线路」；源可在 UI 测试与禁用。
- [分享页加密/需 JS 解析，无法直接播放] → 先支持「HTTP 探测 + 正则/JSON 提取 m3u8」的轻量解析；解析失败明确提示并允许换线路；高级解密（如 AES/DRM）不做。
- [macOS 沙盒/网络权限] → macOS 需开启 App Sandbox network client + 无沙盒调试或配置 `com.apple.security.network.client`；release 需注意签名/公证（非目标）。
- [libmpv 在 macOS 首次集成/编译] → 使用官方 `media_kit_libs_macos_video` 预编译产物，避免手动编译；锁定版本。
- [去重过严误合并不同片] → 归一化规则保守（仅去空白/大小写/明确后缀），可配置开关。
- [GBK 编码源] → dio 按需用 `latin1/utf8` 探测；解析失败则该源跳过。

## Migration Plan

绿地项目，无既有系统。无部署/回滚需求。步骤：`flutter create` 骨架 → 数据层 → 播放层 → UI → 端到端验证（本地真实源播放）。

## Open Questions

- 是否接入 TMDb 刮削（海报/评分增强）？—— 首版不做，后续可作为独立 capability。
- Android TV 是否复用同一 Dart 代码？—— 是，macOS 稳定后启用 `android` target 与 D-pad 适配即可。
- 是否需要本地 SQLite 做离线收藏/历史？—— 首版用 `shared_preferences`，量大再升级。
