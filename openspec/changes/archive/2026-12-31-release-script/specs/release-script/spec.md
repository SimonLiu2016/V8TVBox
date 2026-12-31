## Purpose

定义一键发布脚本对外的行为契约：从版本号到 DMG、本机部署、git tag、远程推送与 GitHub Release 的端到端流程，以及各阶段的失败处理与安全边界。

## ADDED Requirements

### Requirement: 一键发布入口
仓库 SHALL 提供 `scripts/release.sh`，默认按顺序执行：环境检查 → 版本号计算 → 质量门禁 → Release 构建 → DMG 打包 → 本机部署 → 版本/CHANGELOG 提交 → 打 tag → 推送远程 → GitHub Release。任一步失败 SHALL 中止后续步骤并非零退出。

#### Scenario: 默认全流程
- **WHEN** 用户在干净工作区执行 `./scripts/release.sh --patch -y`
- **THEN** 脚本完成 bump、构建、打包、部署、提交、tag、push 与 Release
- **AND** 结束时打印版本号、tag、Release URL、DMG 路径与 SHA256

#### Scenario: 工作区不干净
- **WHEN** `git status --porcelain` 非空且未传 `--dirty`
- **THEN** 脚本在 preflight 阶段报错退出，不修改任何文件或 tag

#### Scenario: 已存在同名 tag
- **WHEN** 本地或远程已存在 `vX.Y.Z`
- **THEN** 脚本拒绝发布并提示版本冲突，非零退出

#### Scenario: dry-run
- **WHEN** 传入 `--dry-run`
- **THEN** 脚本只打印将执行的版本号、tag、构建/打包/部署/发布步骤，不执行写操作

### Requirement: 版本号规则
脚本 SHALL 从 `pubspec.yaml` 读取 `version: X.Y.Z+N`，按 `--patch`/`--minor`/`--major` 或显式 `VERSION` 计算目标版本，并将构建号 `N` 加 1；`--current` SHALL 表示使用当前 `X.Y.Z` 且构建号 +1。构建失败或后续步骤失败 SHALL 回滚 `pubspec.yaml` 改动。

#### Scenario: patch bump
- **WHEN** 当前为 `1.0.0+1` 且传入 `--patch`
- **THEN** 目标版本为 `1.0.1`，构建号 `2`
- **AND** `flutter build macos` 收到 `--build-name=1.0.1 --build-number=2`

#### Scenario: 显式版本
- **WHEN** 传入 `1.2.0`
- **THEN** 目标版本为 `1.2.0`，构建号 `N+1`，且拒绝非法格式（非 `X.Y.Z`）

#### Scenario: 失败回滚
- **WHEN** 构建或测试步骤失败
- **THEN** `pubspec.yaml` 恢复原值，本地无新增提交与 tag

### Requirement: 质量门禁
发布前脚本 SHALL 运行 `flutter analyze` 与 `flutter test`，任一失败 SHALL 中止发布；`--skip-tests` SHALL 可显式跳过两者。

#### Scenario: 测试失败中止
- **WHEN** `flutter test` 返回非零
- **THEN** 脚本中止且不产生 DMG、不部署、不提交

### Requirement: 构建与签名校验
脚本 SHALL 使用 release 模式构建 macOS 应用，并校验产物 `CFBundleShortVersionString` 等于目标版本号；当前默认使用 ad-hoc 签名，并校验 `codesign --verify --deep --strict` 通过。

#### Scenario: 版本不一致
- **WHEN** 产物 Info.plist 的 `CFBundleShortVersionString` 不等于目标版本
- **THEN** 脚本报错中止，不打包、不部署

#### Scenario: 签名校验失败
- **WHEN** `codesign --verify --deep --strict` 失败
- **THEN** 脚本报错中止，不部署

### Requirement: DMG 打包
脚本 SHALL 生成 `build/dist/tvbox-macos-vX.Y.Z.dmg` 与对应 `.sha256` 文件；DMG 内包含 `tvbox.app` 与 `/Applications` 快捷方式。首选 `create-dmg`，其失败或超时 SHALL 自动回退到 `hdiutil create`。

#### Scenario: 生成安装包
- **WHEN** 构建成功并进入打包阶段
- **THEN** 产出非空 DMG 与 SHA256 校验文件

#### Scenario: create-dmg 不可用
- **WHEN** `create-dmg` 失败或超时
- **THEN** 脚本使用 `hdiutil` 产出等价 DMG 并继续发布

### Requirement: 本机部署
脚本 SHALL 将产物部署到 `/Applications/tvbox.app`：先按完整可执行路径停止旧实例（SIGTERM，超时后 SIGKILL），再原子替换、校验签名、清除 quarantine 属性并启动。`--no-deploy` SHALL 跳过本步。

#### Scenario: 覆盖安装
- **WHEN** 进入部署阶段
- **THEN** `/Applications/tvbox.app` 为本次构建版本且已验证签名
- **AND** 旧进程被优雅停止后重新启动新版本

#### Scenario: 部署目标异常
- **WHEN** 目标路径不是预期的 `/Applications/tvbox.app`
- **THEN** 脚本拒绝执行删除/替换操作并非零退出

### Requirement: 提交与附注 tag
成功构建后脚本 SHALL 提交版本变更（`pubspec.yaml`，以及生成/更新的 `CHANGELOG.md`）并创建附注 tag `vX.Y.Z`，tag 正文包含上次 tag 以来的提交列表与版本/日期信息；`--no-changelog` SHALL 跳过 CHANGELOG。

#### Scenario: 首次发布
- **WHEN** 仓库无任何 tag
- **THEN** tag 正文列出仓库全部提交（排除 `chore(release)` 提交）

#### Scenario: 后续发布
- **WHEN** 存在上一个 tag `vA.B.C`
- **THEN** tag 正文仅列 `vA.B.C..HEAD` 的提交

### Requirement: 远程推送与网络回退
脚本 SHALL 推送当前分支与 tag 到 `origin`；直接推送失败时 SHALL 依次尝试 `~/.proxy_profile`、本机常见代理端口（7897/7890/6160/10808/1080）以及 SSH 地址，任一成功即可。`--no-push` SHALL 跳过推送并保留本地提交与 tag。

#### Scenario: 直连失败回退代理
- **WHEN** 直接 `git push` 失败且本地代理端口可用
- **THEN** 脚本通过代理推送成功

#### Scenario: 全部失败
- **WHEN** 所有推送方式均失败
- **THEN** 脚本保留本地提交与 tag，并以非零退出并打印手工推送命令

### Requirement: GitHub Release
推送成功后脚本 SHALL 通过 `gh release create` 为 tag 创建 Release，标题含版本号，正文使用本次 release notes，并上传 DMG 与 SHA256 文件；`--no-release` SHALL 跳过；`gh` 未认证时应降级为提示并不视为失败。

#### Scenario: 创建 Release 并上传附件
- **WHEN** 推送成功且 `gh` 已登录
- **THEN** 远程存在 tag 对应的 Release 且附件包含 DMG 与 SHA256

#### Scenario: 跳过 Release
- **WHEN** 传入 `--no-release`
- **THEN** 脚本不创建 Release，其余步骤照常完成

### Requirement: 可重复执行
脚本 SHALL 在每一步输出清晰的步骤名与结果；重复执行时 SHALL 能识别已存在的 tag 并拒绝覆盖，且不留下半完成的版本提交。

#### Scenario: 重复发布同版本
- **WHEN** 用户对同一版本再次执行发布
- **THEN** preflight 拒绝并提示 tag 已存在
