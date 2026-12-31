## 1. 标准 `sources.json` 与内置资产

- [x] 1.1 读取仓库最新 `视频源清单.md`，生成仓库根目录标准 `sources.json`（含最新全部可用源），并在 `pubspec.yaml` 中注册 `sources.json` 为内置 Flutter asset
- [x] 1.2 新增 `lib/services/source_sync_service.dart`：实现 `parseSourcesJson`（兼容数组与对象两种结构）、`mergeSources` 智能合并纯函数、本机 `V8TV/sources.json` 原子读写与远程订阅 URL 拉取

## 2. 接入应用状态与设置页订阅管理

- [x] 2.1 更新 `lib/services/config_service.dart` 与 `lib/state/app_state.dart`：持久化订阅 URL，启动时优先加载本机 `V8TV/sources.json`（无则从内置 `sources.json` 资产初始化），启动后后台异步同步远程订阅并支持手动触发与本地重载
- [x] 2.2 更新 `lib/ui/settings/settings_page.dart`：新增「外置源配置与远程订阅」卡片（编辑/保存订阅 URL、立即同步订阅源并提示新增/更新数、显示并一键复制本机 `sources.json` 路径、重新加载本地文件）

## 3. 测试与本地 Release 构建替换

- [x] 3.1 补充单元测试（`test/`）：覆盖 `parseSourcesJson`（对象/数组/异常容错）、`mergeSources`（新增追加、保留用户禁用状态、保留私有源、按 API 去重更新）
- [x] 3.2 运行 `./scripts/release.sh --patch --no-push --no-release --no-changelog -y`（含 `flutter analyze` + `flutter test` + Release 构建 + 替换并启动 `/Applications/V8视听.app`）
