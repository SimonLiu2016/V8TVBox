## Why

目前发布一个 macOS 版本需要手工串起「改版本号 → 构建 → 打包 DMG → 部署到 /Applications → 提交 → 推送 → 打 tag → 建 GitHub Release」十余个易漏步骤，而且本机 HTTPS 直连 GitHub 不稳定、`create-dmg` 依赖 Finder 自动化。把这条链路固化为一个可重复、失败即中止的脚本，才能做到一条命令发版且不会留下半发布状态。

## What Changes

- 新增 `scripts/release.sh`：一条命令完成 构建 → 部署 → 打包 → 版本 bump/CHANGELOG → 附注 tag → 推送（直连/代理/SSH 回退）→ GitHub Release（上传 DMG + SHA256）。
- 版本号自动化：读取 `pubspec.yaml` 的 `X.Y.Z+N`，`--patch/--minor/--major` 或显式 `VERSION` 自动 bump 并将构建号 +1；首次发布可用 `--current` 直接打当前版本。
- 构建与包装：`flutter build macos --release --build-name/--build-number`，产物输出 `build/dist/tvbox-macos-vX.Y.Z.dmg` 与 `.sha256`；`create-dmg` 失败（无 Finder 自动化）自动回退 `hdiutil`。
- 本机部署：停旧实例（按 bundle 内可执行文件精确匹配）→ `ditto` 替换 `/Applications/tvbox.app` → `codesign --verify` → 清 quarantine → 重启。
- 发布：附注 tag `vX.Y.Z`（含上次 tag 以来的提交）；`gh release create` 上传 DMG/SHA256；`--no-push`/`--no-release`/`--no-deploy`/`--skip-tests`/`--dry-run` 开关；任一步失败回滚版本改动并中止。
- README 增加「发布」章节。

## Capabilities

### New Capabilities
- `release-script`: 一键发布脚本的行为契约：参数与默认流程、版本号规则、构建/部署/打包、tag 与推送回退、GitHub Release、失败回滚与安全约束。

### Modified Capabilities
（无）

## Impact

- 新增 `scripts/release.sh`、`CHANGELOG.md`（首次发布生成）、`build/dist/`（产物，已在 `.gitignore` 之外需忽略或仅本地保留）。
- `README.md` 增加发布说明。
- 不改动应用代码与运行时行为；不引入新的 Dart 依赖。
