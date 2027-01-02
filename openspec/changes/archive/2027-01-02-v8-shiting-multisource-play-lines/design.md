## Context

本地 SQLite `videos` 表按 `(source_id, vod_id)` 主键存储全部源的影片记录，同一影片（相同 `normalized_title`）通常在 2–6 个采集源中都有收录。此前 `DetailPage._load()` 仅根据 `widget.item.sourceId` 请求单个源的详情，一旦该源为官采或临时故障，用户无法自动获得其他源的直链线路。

## Goals / Non-Goals

**Goals:**
- 详情页自动并发聚合同一影片在最多 6 个已启用源中的详情与播放线路。
- 自动过滤纯官采网页线路（`v.qq.com`、`iqiyi.com`、`youku.com`、`bilibili.com`、`mgtv.com`、`le.com`、`tv.sohu.com`、`1905.com` 等无直链后缀地址），并让 `.m3u8`/`.mp4` 直链线路排在最前。
- 多源合并时在路线名上附带源名（如 `非凡资源 · ffm3u8`），单源失败容错静默降级。

**Non-Goals:**
- 不内置第三方 VIP 网页解析接口（仅使用可稳定直连播放的媒体流地址）。

## Decisions

1. **官采网页判定**：URL 不含 `.m3u8`/`.mp4` 等媒体后缀，且 host 命中常见视频官网域名（或线路名本身为 `qq`/`qiyi`/`youku`/`bilibili`/`mgtv`/`sohu` 且无直链后缀）时，判定为不可直接播放的官采网页线路并过滤。
2. **多源并发上限**：从 SQLite 查出同片所有 `(source_id, vod_id)`，按用户已启用源的优先级排序，最多并发拉取前 6 个源，单源超时/报错不影响其余源返回，保证详情页打开仍保持秒开体验。
