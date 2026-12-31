## 1. 脚本骨架

- [x] 1.1 新建 `scripts/release.sh`（bash，`set -euo pipefail`）+ 参数解析（`--patch/--minor/--major`、`VERSION`、`--current`、`-y`、`--dirty`、`--skip-tests`、`--no-changelog`、`--no-deploy`、`--no-push`、`--no-release`、`--dry-run`、`-h`）
- [x] 1.2 公共函数：颜色日志、`step/ok/warn/die`、flutter 定位（PATH → `/Users/simon/Applications/MyApplications/flutter/bin`）、工具检查

## 2. 版本与门禁

- [x] 2.1 读取/解析 `pubspec.yaml` 的 `version: X.Y.Z+N`，按 bump 规则计算目标版本与构建号；校验显式版本 `X.Y.Z`
- [x] 2.2 preflight：macOS、git 仓库、origin、工作区干净（`--dirty` 例外）、本地/远程 tag 不存在
- [x] 2.3 质量门禁：`flutter analyze` + `flutter test`（`--skip-tests` 可跳过）

## 3. 构建、打包、部署

- [x] 3.1 构建：`flutter build macos --release --build-name --build-number`；PlistBuddy 校验 `CFBundleShortVersionString`
- [x] 3.2 打包：临时目录 + `Applications` 软链；`create-dmg`（timeout 60）失败回退 `hdiutil`；产出 `.dmg` 与 `.sha256` 到 `build/dist/`
- [x] 3.3 部署：路径白名单断言、精确停旧进程、`ditto` 替换 `/Applications/tvbox.app`、`codesign --verify --deep --strict`、清 quarantine、重启

## 4. 提交、tag、推送、Release

- [x] 4.1 失败回滚：trap 恢复 `pubspec.yaml`；成功路径提交版本与 CHANGELOG（可 `--no-changelog`）
- [x] 4.2 附注 tag `vX.Y.Z`：notes 由 `LAST_TAG..HEAD` 提交生成（首次列全部）
- [x] 4.3 推送：直连 → `~/.proxy_profile` → 代理端口 7897/7890/6160/10808/1080 → SSH URL 回退；`--no-push` 跳过
- [x] 4.4 GitHub Release：`gh release create` 上传 DMG + SHA256；未登录降级；`--no-release` 跳过
- [x] 4.5 总结输出：版本、commit、tag、Release URL、DMG 路径与 SHA256、安装路径

## 5. 验证与文档

- [x] 5.1 `bash -n` 语法检查 + `--dry-run` 冒烟（不改文件）
- [x] 5.2 README 增加「发布」章节（用法、首次 `--current`、回退/失败处理、ad-hoc 提示）
- [x] 5.3 更新 `.gitignore` 忽略 `build/dist/`；`shellcheck`（如可用）无 error
- [x] 5.4 提交脚本与文档，准备首次发布（不自动执行推送/发布）
