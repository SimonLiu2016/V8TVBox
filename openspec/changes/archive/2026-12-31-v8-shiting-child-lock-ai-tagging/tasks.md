## 1. 成人内容规则引擎与 SQLite v3 无损升级

- [x] 1.1 新增 `lib/services/adult_classifier.dart`：实现本地成人内容识别规则 `isAdultContent(...)`（支持 `typeName`/`title`/`remarks`/`aiTags` 判定并避免误伤正常词如「成人礼」）
- [x] 1.2 扩展 `lib/models/models.dart` 中 `VideoItem` 新增 `isAdult` 与 `aiTags` 字段
- [x] 1.3 升级 `lib/services/catalog_db.dart` 至 SQLite v3（`onUpgrade` 无损添加 `is_adult`/`ai_tags`/`ai_tagged` 列并回扫存量数据；`upsertVideos` 改为 `ON CONFLICT DO UPDATE` 保留已有 AI 标注；`queryVideos`/`searchLocal` 支持 `excludeAdult` 过滤及 `ai_tags` 检索；提供待打标影片查询与批量更新方法）

## 2. AI 批量视频打标签服务与配置持久化

- [x] 2.1 新增 `lib/services/ai_tagging_service.dart`：实现 OpenAI 兼容 `/v1/chat/completions` 批量打标（每批 25 部、自动剥离 Markdown 代码块解析 JSON、复用 macOS 系统代理、支持测试连接/暂停/恢复/重置进度）
- [x] 2.2 更新 `lib/services/config_service.dart` 与 `lib/state/app_state.dart`：持久化儿童保护开关（默认 `true`）、可选 4 位 PIN 码与 AI 打标配置；全链路透传 `childProtectionEnabled`（首页/分类/本地搜索/远程流式搜索全部强制过滤成人内容）

## 3. UI 全面接入儿童保护与 AI 打标签控制

- [x] 3.1 更新 `lib/ui/settings/settings_page.dart`：新增「儿童保护」卡片（默认开启、关闭二次确认/可选 PIN 码保护）、通用「AI 能力配置」卡片（多 AI 源增删改与单选启用、`/v1` 自动补全、智能直连/代理回退、`/v1/models` 动态拉取下拉选择模型与测试连接）以及独立「视频标签管理」卡片（批量打标签、暂停/重置、空闲自动打标）
- [x] 3.2 更新 `lib/ui/category/search_page.dart`、`lib/ui/category/category_page.dart` 与 `lib/ui/detail/detail_page.dart`：儿童保护开启时隐藏「伦理/成人」题材标签并实时刷新过滤结果；详情页展示 AI 生成的语义标签

## 4. 单元测试与本地 Release 构建替换

- [x] 4.1 补充单元测试（`test/`）：覆盖 `AdultContentClassifier` 正反例（含「成人礼」不误伤）、`AiTaggingService` JSON 响应解析（含 Markdown 代码块容错）与儿童保护默认开启逻辑
- [x] 4.2 运行 `./scripts/release.sh --patch --no-push --no-release --no-changelog -y`（含 `flutter analyze` + `flutter test` + Release 构建 + 替换并启动 `/Applications/V8视听.app`）
