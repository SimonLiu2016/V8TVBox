## Why

部分外部采集源（如纯官采源 `jianan` 建安）返回的播放地址是腾讯视频、优酷、B站、爱奇艺等官网网页链接（`qq`/`youku`/`bilibili`/`qiyi`），而非可直接播放的 `.m3u8`/`.mp4` 视频流；同时影片详情页目前仅请求列表去重后选中的单个 `sourceId`，导致即使同片在其他源（如非凡、无水印等）拥有高清直链，用户打开详情页仍只看到无法解析的官采线路。

## What Changes

- **移除纯官采源 `jianan`**：从 `sources.json` 移除只返回官采网页链接的 `jianan` 源。
- **自动过滤官采网页线路并优先直链**：在 `parsePlaySources` 与 `Episode` 中识别腾讯/优酷/爱奇艺/B站/芒果等官网网页 URL，自动过滤不可直播的官采线路，并将包含 `.m3u8`/`.mp4` 直链的线路排在最前。
- **详情页多源线路聚合**：打开影片详情页时，按 `normalized_title` 从本地 SQLite 查出同片在所有已启用源中的 `(source_id, vod_id)`，并发拉取并合并所有源的可播线路（标注来源源名称，自动去重、单源失败不影响其余源），确保点击即可播放高清直链。

## Capabilities

### New Capabilities
- `v8tv-multisource-play-lines`: 详情页跨源播放线路聚合与不可直播官采网页线路自动过滤。

### Modified Capabilities
- （无破坏性修改）

## Impact

- `sources.json`（移除 `jianan`）
- `lib/models/models.dart`（`Episode.isOfficialWebPage`）
- `lib/data/maccms_client.dart`（`parsePlaySources` 过滤纯官采网页线路并按直链优先排序）
- `lib/services/catalog_db.dart`（新增 `findSourceRefsByTitle`）
- `lib/state/app_state.dart`（新增 `fetchAggregatedDetail` 多源并发详情与线路聚合）
- `lib/ui/detail/detail_page.dart`（切换调用 `fetchAggregatedDetail`）
