## Context

见 `proposal.md` - Why。仓库为 Flutter macOS 应用，`pubspec.yaml` 版本 `1.0.0+1`，产物在 `build/macos/Build/Products/Release/tvbox.app`（ad-hoc 签名，沙箱 + network.client）。本机约束：HTTPS 直连 GitHub 不稳定，SSH 可认证，本地代理 `127.0.0.1:7897` 可用；`create-dmg` 1.2.1 依赖 Finder 自动化，可能失败；可用同级 `V8WorkToolbox/scripts/release.sh` 与 `deploy_local.sh` 的既有经验（网络/代理回退、精确停进程、部署路径断言）。

## Goals / Non-Goals

**Goals**
- 单脚本 `scripts/release.sh`，一条命令完成构建 → 部署 → 打包 → 版本/CHANGELOG 提交 → 附注 tag → 推送（带网络回退）→ GitHub Release。
- 任何失败点都可安全中止并回滚版本改动；不留下半发布状态。
- 可重复执行，同版本重复发布被拒绝。
- 支持 dry-run、分阶段跳过开关，便于调试与部分执行。

**Non-Goals**
- 不引入 Developer ID 签名 / 公证（后续升级：脚本保留 `SIGN_IDENTITY` 变量位）。
- 不实现 CI / 远程构建。
- 不改应用功能与运行时行为。

## Decisions

### 单脚本 + flag 开关
`scripts/release.sh` 一个入口，内部函数按阶段组织，开关：`--patch|--minor|--major`、显式 `VERSION`、`--current`、`-y/--yes`、`--dirty`、`--skip-tests`、`--no-changelog`、`--no-deploy`、`--no-push`、`--no-release`、`--dry-run`。理由：与用户「一条命令走完」诉求一致，且每个阶段可单独跳过复现问题。备选：拆 `build.sh`/`deploy.sh`/`publish.sh` 三脚本——更模块化，但组合调用与状态传递更繁琐，放弃。

### 版本先改后提交，失败回滚
发布流程开始先修改 `pubspec.yaml`（不提交），构建与测试用新版本号；全部构建/打包成功后再提交 `chore(release): bump version to vX.Y.Z` 与 CHANGELOG。`trap` 记录原始 pubspec 内容，失败时 `git checkout -- pubspec.yaml`（或写回原内容）。理由：避免先提交后构建失败留下「版本已升但没产物」的脏提交。备选：先构建再改版本（需两次构建），放弃。

### 构建参数显式传版本
`flutter build macos --release --build-name X.Y.Z --build-number N`，避免依赖 Xcode 工程里的 `MARKETING_VERSION`。构建后用 `PlistBuddy` 校验 `Contents/Info.plist` 的 `CFBundleShortVersionString == X.Y.Z`。理由：单点真相在 `pubspec.yaml`。

### DMG：create-dmg 优先，hdiutil 回退
临时目录含 `tvbox.app` 与 `Applications -> /Applications` 符号链接。先 `timeout 60 create-dmg --app-drop-link ...`；非零/超时则 `hdiutil create -srcfolder <tmp> -volname "冬瓜TV" -format UDZO -ov <dmg>`。产物命名 `tvbox-macos-vX.Y.Z.dmg`，SHA256 用 `shasum -a 256`。理由：create-dmg 界面更好但依赖 Finder 自动化；hdiutil 稳定无交互。

### 部署：精确停进程 + 路径白名单
`INSTALL_DIR=/Applications`、`APP_NAME=tvbox`、`TARGET_APP=/Applications/tvbox.app`，执行前断言 `TARGET_APP == "$INSTALL_DIR/$APP_NAME.app"` 且以 `.app` 结尾；`pgrep -f "$TARGET_APP/Contents/MacOS/$APP_NAME"` 停止旧实例（SIGTERM，等最多 8s，再 SIGKILL）；`rm -rf "$TARGET_APP"` + `ditto "$SOURCE_APP" "$TARGET_APP"`；`codesign --verify --deep --strict`；`xattr -dr com.apple.quarantine`；`open "$TARGET_APP"`。理由：沿用 V8WorkToolbox 踩坑经验（裸 pgrep 会误杀同名进程）。

### 推送网络回退链
`git push origin main` 直连 → 若失败，`source ~/.proxy_profile` 后重试 → 遍历本机端口 `7897 7890 6160 10808 1080` 设置 `http_proxy/https_proxy/HTTP_PROXY/HTTPS_PROXY` 重试 → SSH URL `ssh://git@github.com/SimonLiu2016/V8TVBox.git`（从 HTTPS origin 推导 `owner/repo`，用 `git push <ssh-url> main` + `git push <ssh-url> tag`，不改用户 remote 配置）。任一成功即继续；全失败非零退出并打印手工命令。理由：实测 HTTPS 直连不通而 SSH/代理可用。

### Tag 与 Release Notes
tag 名 `vX.Y.Z`，附注正文由 `LAST_TAG..HEAD` 提交（排除 `chore(release)`/`docs(changelog)`）生成；首次无 tag 时列全部提交（最近 30 条上限）；写入文件作为 `git tag -a -F` 与 `gh release create --notes-file` 共用。CHANGELOG.md 沿用 V8WorkToolbox 的「标题后插入」格式；`--no-changelog` 跳过。理由：保持同工作区习惯。

### GitHub Release
`gh release create "$TAG" <dmg> <dmg>.sha256 --title "冬瓜TV $TAG" --notes-file "$NOTES" --verify-tag`；`gh auth status` 失败时降级为提示（不失败）；`--no-release` 跳过。

### dry-run 与确认
`--dry-run` 打印计划后退出（不写文件）。无 `-y` 时在构建前交互确认一次（显示版本、tag、部署路径、是否 Release）。非交互/CI 场景用 `-y`。

## Risks / Trade-offs

- [create-dmg 挂起] → `timeout 60` 包裹，失败自动 hdiutil 回退。
- [HTTPS 直连 GitHub 超时] → 代理/SSH 回退链；仍失败则保留本地 tag 并退出非零。
- [ad-hoc 签名 DMG 在他人 Mac 被 Gatekeeper 拦] → README 说明「右键打开」；后续换 Developer ID 只需替换签名步骤。
- [版本号回滚不彻底] → `trap` 中保存原 pubspec 内容并恢复；构建失败时子进程已退出，恢复安全。
- [git 状态变化（如 changelog 提交）后推送分支出错] → 推送失败时提示手工命令，本地提交/tag 完整保留。
- [停旧进程误杀] → 仅匹配完整 bundle 内可执行路径；不使用裸 `pgrep tvbox`。
- [重复发布同版本] → preflight 检查本地与远程 tag 存在则拒绝。

## Migration Plan

- 首次发布：`./scripts/release.sh --current -y`（或显式 `1.0.0`）——将当前 `1.0.0+1` 打为 `v1.0.0`、构建号 2。
- 后续：`./scripts/release.sh --patch -y` / `--minor` / `--major`。
- 回滚：脚本失败不产生 tag/提交；若已推送但需撤回，手工 `git tag -d`、`git push origin :refs/tags/vX.Y.Z`、`gh release delete vX.Y.Z`。

## Open Questions

（无）
