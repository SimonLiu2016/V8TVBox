## Purpose

修复首页与分类页无法显示任何视频海报与缩略图的缺陷，确保从 Maccms 视频源获取完整的图片地址与元数据，并在 macOS 沙盒环境下兼容 HTTP 图床与常见防盗链限制。

## ADDED Requirements

### Requirement: 列表请求返回完整海报与元数据

向 Maccms 采集站拉取首页推荐与分类视频列表时，客户端 SHALL 请求包含完整媒体字段的列表接口（如 `ac=videolist`），确保解析出的每个影片条目均包含 `vod_pic` 海报地址以及年份、地区、评分等元数据；同时分类树查询 SHALL 继续正常获取顶层与子分类结构。

#### Scenario: 首页加载并展示海报与缩略图
- **WHEN** 用户打开应用进入首页且至少一个启用源可用
- **THEN** 列表接口返回包含 `vod_pic` 的影片数据
- **AND** Hero 大图与下方横向卡片均成功渲染对应的影片海报/缩略图，而非全部灰色占位块

#### Scenario: 分类页加载并展示海报网格
- **WHEN** 用户切换至电影或剧集分类页（含切换子分类）
- **THEN** 分类列表正常展示子分类标签
- **AND** 网格中的海报卡片均渲染对应的影片封面图

### Requirement: macOS 图床网络与防盗链兼容

应用在 macOS 上加载远程海报图片时，SHALL 允许加载 `http://` 与 `https://` 图片地址，并携带标准浏览器请求头（`User-Agent`）；当单个图片 URL 确实失效时，SHALL 优雅降级为占位视觉而不阻塞其他卡片渲染。

#### Scenario: 加载 HTTP 协议或校验 User-Agent 的海报图
- **WHEN** 视频源返回的 `vod_pic` 使用 `http://` 协议或所在图床校验 `User-Agent`
- **THEN** 图片请求不被 macOS ATS 拦截且能正常下载并显示

#### Scenario: 个别图片 URL 失效
- **WHEN** 某条影片的 `vod_pic` 返回 404 或为空
- **THEN** 仅该卡片显示统一的暗色占位图标，同页其他有效图片正常渲染
