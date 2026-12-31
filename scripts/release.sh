#!/usr/bin/env bash
# ==============================================================================
# V8 视听（V8TVBox）一键发布脚本
#
# 流程：preflight → version → 门禁(analyze/test) → build(release) → package(DMG)
#      → deploy(/Applications) → commit(版本/CHANGELOG) → tag → push → GitHub Release
#
# 任一步失败即中止；构建完成前的失败会自动回滚 pubspec.yaml 版本改动。
#
# 用法：
#   ./scripts/release.sh --patch -y           # 自动 patch 版本 + 全自动
#   ./scripts/release.sh --minor -y
#   ./scripts/release.sh --major -y
#   ./scripts/release.sh 1.2.0 -y             # 显式版本
#   ./scripts/release.sh --current -y         # 不改版本号，构建号 +1（首次发布用）
#   ./scripts/release.sh --patch --dry-run    # 只打印计划，不写任何东西
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# 常量 / 参数
# ------------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_ROOT}"

APP_NAME="V8TV"
DISPLAY_APP_NAME="V8视听"
BUNDLE_ID="com.v8en.tv"
INSTALL_DIR="/Applications"
TARGET_APP="${INSTALL_DIR}/${DISPLAY_APP_NAME}.app"
LEGACY_TARGET_APP="${INSTALL_DIR}/${APP_NAME}.app"
DIST_DIR="${PROJECT_ROOT}/build/dist"
PUBSPEC_FILE="${PROJECT_ROOT}/pubspec.yaml"

BUMP_TYPE=""
CUSTOM_VERSION=""
USE_CURRENT=false
AUTO_CONFIRM=false
ALLOW_DIRTY=false
SKIP_TESTS=false
NO_CHANGELOG=false
NO_DEPLOY=false
NO_PUSH=false
NO_RELEASE=false
DRY_RUN=false

FLUTTER_BIN=""
TARGET_VERSION=""
TARGET_BUILD=""
CURRENT_VERSION=""
CURRENT_BUILD=""
TAG_NAME=""
ORIGINAL_PUBSPEC=""
BUILD_OK=false
VERSION_COMMITTED=false
CHANGELOG_EXISTED=false
NOTES_FILE=""
TMP_DIR=""
RELEASE_URL=""

RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; CYAN=$'\033[0;36m'; BOLD=$'\033[1m'; NC=$'\033[0m'
step() { echo -e "\n${BOLD}${CYAN}▶ [$1]${NC} $2"; }
ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
warn() { echo -e "  ${YELLOW}!${NC} $1"; }
info() { echo -e "  ${CYAN}·${NC} $1"; }
die()  { echo -e "\n${RED}✗ 中止@[$1]${NC} $2" >&2; exit 1; }

usage() {
  cat << EOF
V8 视听 一键发布脚本

用法:
  ./scripts/release.sh [options] [VERSION] [-y]

版本参数（三选一，默认 --patch）:
  --patch                补丁号 +1   (1.0.0 -> 1.0.1)
  --minor                次版本 +1   (1.0.0 -> 1.1.0)
  --major                主版本 +1   (1.0.0 -> 2.0.0)
  VERSION                显式版本（如 1.2.0）
  --current              不改版本号，仅构建号 +1（首次发布用，如 1.0.0+1 -> +2）

选项:
  -y, --yes              全自动模式，跳过交互确认
  --dry-run              只打印将执行的计划，不做任何写操作
  --dirty                允许脏工作区（会先自动 git add -A && commit，需配合 -y）
  --skip-tests           跳过 flutter analyze / flutter test
  --no-changelog         不改写 CHANGELOG.md
  --no-deploy            不安装到 /Applications
  --no-push              不推送远程（仅本地提交 + tag）
  --no-release           不创建 GitHub Release（不上传 DMG）
  -h, --help             显示帮助

退出码:
  0 成功；非 0 失败（失败会回滚版本改动，不留下 tag）

示例:
  ./scripts/release.sh --patch -y
  ./scripts/release.sh 1.2.0 -y
  ./scripts/release.sh --current -y
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --patch) BUMP_TYPE="patch"; shift ;;
    --minor) BUMP_TYPE="minor"; shift ;;
    --major) BUMP_TYPE="major"; shift ;;
    --current) USE_CURRENT=true; shift ;;
    -y|--yes) AUTO_CONFIRM=true; shift ;;
    --dirty) ALLOW_DIRTY=true; shift ;;
    --skip-tests) SKIP_TESTS=true; shift ;;
    --no-changelog) NO_CHANGELOG=true; shift ;;
    --no-deploy) NO_DEPLOY=true; shift ;;
    --no-push) NO_PUSH=true; shift ;;
    --no-release) NO_RELEASE=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      if [[ -z "${CUSTOM_VERSION}" && "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        CUSTOM_VERSION="$1"; shift
      else
        echo "未知参数: $1" >&2; usage >&2; exit 2
      fi
      ;;
  esac
done

# 默认 patch（未指定任何版本方式时）
if [[ -z "${BUMP_TYPE}" && -z "${CUSTOM_VERSION}" && "${USE_CURRENT}" == false ]]; then
  BUMP_TYPE="patch"
fi

# ------------------------------------------------------------------------------
# 工具函数
# ------------------------------------------------------------------------------
find_flutter() {
  if command -v flutter >/dev/null 2>&1; then
    FLUTTER_BIN="$(command -v flutter)"
    return 0
  fi
  local c
  for c in "${HOME}/Applications/MyApplications/flutter/bin/flutter" \
           "${HOME}/flutter/bin/flutter" \
           "/opt/homebrew/bin/flutter" \
           "/usr/local/bin/flutter"; do
    if [[ -x "${c}" ]]; then
      FLUTTER_BIN="${c}"
      return 0
    fi
  done
  return 1
}

# 解析 pubspec.yaml 的 version: X.Y.Z+N
read_pubspec_version() {
  local line
  line="$(grep -E '^version:[[:space:]]*' "${PUBSPEC_FILE}" | head -n1 || true)"
  [[ -n "${line}" ]] || return 1
  local ver="${line#version:}"
  ver="${ver//[[:space:]]/}"
  if [[ "${ver}" =~ ^([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)$ ]]; then
    CURRENT_VERSION="${BASH_REMATCH[1]}"
    CURRENT_BUILD="${BASH_REMATCH[2]}"
  elif [[ "${ver}" =~ ^([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
    CURRENT_VERSION="${BASH_REMATCH[1]}"
    CURRENT_BUILD="0"
  else
    return 1
  fi
  return 0
}

compute_target_version() {
  if [[ -n "${CUSTOM_VERSION}" ]]; then
    TARGET_VERSION="${CUSTOM_VERSION}"
  elif [[ "${USE_CURRENT}" == true ]]; then
    TARGET_VERSION="${CURRENT_VERSION}"
  else
    local major minor patch
    IFS='.' read -r major minor patch <<< "${CURRENT_VERSION}"
    case "${BUMP_TYPE}" in
      patch) patch=$((patch + 1)) ;;
      minor) minor=$((minor + 1)); patch=0 ;;
      major) major=$((major + 1)); minor=0; patch=0 ;;
    esac
    TARGET_VERSION="${major}.${minor}.${patch}"
  fi
  TARGET_BUILD=$((CURRENT_BUILD + 1))
  TAG_NAME="v${TARGET_VERSION}"
}

write_pubspec_version() {
  local newline="version: ${TARGET_VERSION}+${TARGET_BUILD}"
  if grep -qE '^version:[[:space:]]*' "${PUBSPEC_FILE}"; then
    sed -i '' -E "s|^version:.*|${newline}|" "${PUBSPEC_FILE}"
  else
    printf '\n%s\n' "${newline}" >> "${PUBSPEC_FILE}"
  fi
}

restore_pubspec() {
  if [[ -n "${ORIGINAL_PUBSPEC}" && -f "${PUBSPEC_FILE}" ]]; then
    if ! printf '%s' "${ORIGINAL_PUBSPEC}" | cmp -s - "${PUBSPEC_FILE}"; then
      printf '%s' "${ORIGINAL_PUBSPEC}" > "${PUBSPEC_FILE}"
      git checkout -- "${PUBSPEC_FILE}" 2>/dev/null || true
      warn "已回滚 pubspec.yaml 版本改动"
    fi
  fi
}

cleanup() {
  local code=$?
  if [[ "${code}" -ne 0 && "${DRY_RUN}" == false && "${VERSION_COMMITTED}" == false ]]; then
    # 尚未产生版本提交：恢复工作区原样，避免留下半发布状态
    if ! git diff --quiet -- "${PUBSPEC_FILE}" 2>/dev/null; then
      git checkout -- "${PUBSPEC_FILE}" 2>/dev/null || restore_pubspec
      warn "已回滚 pubspec.yaml 版本改动"
    fi
    if [[ "${CHANGELOG_EXISTED}" == false && -f "${PROJECT_ROOT}/CHANGELOG.md" ]]; then
      rm -f "${PROJECT_ROOT}/CHANGELOG.md"
    elif [[ -f "${PROJECT_ROOT}/CHANGELOG.md" ]] && ! git diff --quiet -- "${PROJECT_ROOT}/CHANGELOG.md" 2>/dev/null; then
      git checkout -- "${PROJECT_ROOT}/CHANGELOG.md" 2>/dev/null || true
    fi
  fi
  if [[ -n "${TMP_DIR}" && -d "${TMP_DIR}" ]]; then
    rm -rf "${TMP_DIR}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# https://github.com/Owner/Repo → ssh://git@github.com/Owner/Repo.git
ssh_url_from_origin() {
  local url owner repo
  url="$(git remote get-url origin 2>/dev/null || true)"
  # 注意：bash 的 ERE 不支持非贪婪量词，这里先整体捕获再去掉 .git 后缀
  if [[ "${url}" =~ ^https?://github\.com/([^/]+)/([^/]+)$ ]]; then
    owner="${BASH_REMATCH[1]}"
    repo="${BASH_REMATCH[2]%.git}"
    echo "ssh://git@github.com/${owner}/${repo}.git"
    return 0
  fi
  if [[ "${url}" =~ ^git@github\.com:([^/]+)/([^/]+)$ ]]; then
    owner="${BASH_REMATCH[1]}"
    repo="${BASH_REMATCH[2]%.git}"
    echo "ssh://git@github.com/${owner}/${repo}.git"
    return 0
  fi
  echo ""
  return 1
}

# ------------------------------------------------------------------------------
# 1. preflight
# ------------------------------------------------------------------------------
preflight() {
  step "preflight" "检查环境与仓库状态"

  [[ "$(uname -s)" == "Darwin" ]] || die preflight "仅支持 macOS"

  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    die preflight "不是 git 仓库: ${PROJECT_ROOT}"
  fi
  local origin
  origin="$(git remote get-url origin 2>/dev/null || true)"
  [[ -n "${origin}" ]] || die preflight "未配置 origin 远程仓库"
  ok "远程仓库: ${origin}"

  find_flutter || die preflight "找不到 flutter（已尝试 PATH 与 ~/Applications/MyApplications/flutter/bin）"
  ok "flutter: ${FLUTTER_BIN}"

  command -v ditto >/dev/null 2>&1 || die preflight "ditto 不可用"
  command -v codesign >/dev/null 2>&1 || die preflight "codesign 不可用"
  command -v shasum >/dev/null 2>&1 || die preflight "shasum 不可用"
  command -v hdiutil >/dev/null 2>&1 || die preflight "hdiutil 不可用"
  if [[ "${DRY_RUN}" == false && "${NO_RELEASE}" == false ]]; then
    command -v gh >/dev/null 2>&1 || warn "gh 不可用，GitHub Release 步骤将跳过"
  fi

  read_pubspec_version || die preflight "无法解析 pubspec.yaml 的 version（期望 X.Y.Z+N）"
  ok "当前版本: ${CURRENT_VERSION}+${CURRENT_BUILD}"

  local dirty
  dirty="$(git status --porcelain 2>/dev/null || true)"
  if [[ -n "${dirty}" ]]; then
    if [[ "${ALLOW_DIRTY}" == true ]]; then
      warn "工作区不干净（--dirty 已允许）："
      echo "${dirty}" | sed 's/^/    /'
    else
      die preflight "工作区有未提交改动，请先提交/暂存（或加 --dirty）：
${dirty}"
    fi
  else
    ok "工作区干净"
  fi

  # 版本 / tag 冲突检查
  compute_target_version
  ok "目标版本: ${TARGET_VERSION}+${TARGET_BUILD}   TAG: ${TAG_NAME}"

  if git rev-parse -q --verify "refs/tags/${TAG_NAME}" >/dev/null 2>&1; then
    die preflight "本地已存在 tag ${TAG_NAME}，请换一个版本"
  fi
  if [[ "${NO_PUSH}" == false ]]; then
    # 远端检查：HTTPS 直连可能很慢/失败，限时且失败时只警告（推送阶段还有回退链）
    local remote_tags
    if remote_tags="$(timeout 15 git -c http.version=HTTP/1.1 ls-remote --tags origin "refs/tags/${TAG_NAME}" 2>/dev/null)"; then
      if [[ -n "${remote_tags}" ]]; then
        die preflight "远程已存在 tag ${TAG_NAME}，请换一个版本"
      fi
      ok "tag ${TAG_NAME} 未被占用（本地与远程）"
    else
      warn "无法连接 remote 检查 tag（将在推送阶段重试）"
      ok "tag ${TAG_NAME} 未被本地占用"
    fi
  else
    ok "tag ${TAG_NAME} 未被本地占用（--no-push 跳过远程检查）"
  fi
}

# ------------------------------------------------------------------------------
# 2. 计划与确认 / dry-run
# ------------------------------------------------------------------------------
show_plan() {
  echo
  echo -e "${BOLD}================ 发布计划 ================${NC}"
  echo -e "  项目:       ${APP_NAME} (${BUNDLE_ID})"
  echo -e "  当前版本:   ${CURRENT_VERSION}+${CURRENT_BUILD}"
  echo -e "  目标版本:   ${TARGET_VERSION}+${TARGET_BUILD}  → tag ${TAG_NAME}"
  echo -e "  质量门禁:   $([[ "${SKIP_TESTS}" == true ]] && echo '跳过 (--skip-tests)' || echo 'flutter analyze + flutter test')"
  echo -e "  构建:       flutter build macos --release --build-name ${TARGET_VERSION} --build-number ${TARGET_BUILD}"
  echo -e "  打包:       ${DIST_DIR}/V8TV-macos-${TAG_NAME}.dmg (+ .sha256)"
  echo -e "  部署:       $([[ "${NO_DEPLOY}" == true ]] && echo '跳过 (--no-deploy)' || echo "${TARGET_APP}")"
  echo -e "  提交:       pubspec.yaml$([[ "${NO_CHANGELOG}" == true ]] && echo '' || echo ' + CHANGELOG.md')"
  echo -e "  tag:        ${TAG_NAME}（附注）"
  echo -e "  推送:       $([[ "${NO_PUSH}" == true ]] && echo '跳过 (--no-push)' || echo 'origin main + tag（直连→代理→SSH 回退）')"
  echo -e "  Release:    $([[ "${NO_RELEASE}" == true ]] && echo '跳过 (--no-release)' || echo 'gh release create + DMG/SHA256 附件')"
  echo -e "${BOLD}=========================================${NC}"
}

confirm_or_exit() {
  if [[ "${DRY_RUN}" == true ]]; then
    echo -e "\n${YELLOW}--dry-run：以上为计划，不执行任何写操作。${NC}"
    exit 0
  fi
  if [[ "${AUTO_CONFIRM}" == true ]]; then
    return 0
  fi
  local reply
  read -r -p "确认按以上计划发布？[y/N] " reply
  case "${reply}" in
    y|Y|yes|YES) ;;
    *) echo "已取消"; exit 0 ;;
  esac
}

# ------------------------------------------------------------------------------
# 3. 质量门禁
# ------------------------------------------------------------------------------
run_gates() {
  if [[ "${SKIP_TESTS}" == true ]]; then
    warn "已跳过 flutter analyze / flutter test (--skip-tests)"
    return 0
  fi
  step "gates" "质量门禁：flutter analyze"
  if ! "${FLUTTER_BIN}" analyze > /tmp/tvbox_release_analyze.log 2>&1; then
    tail -n 30 /tmp/tvbox_release_analyze.log >&2
    die gates "flutter analyze 未通过（日志 /tmp/tvbox_release_analyze.log）"
  fi
  ok "analyze 通过"

  step "gates" "质量门禁：flutter test"
  if ! "${FLUTTER_BIN}" test > /tmp/tvbox_release_test.log 2>&1; then
    tail -n 30 /tmp/tvbox_release_test.log >&2
    die gates "flutter test 未通过（日志 /tmp/tvbox_release_test.log）"
  fi
  ok "test 通过"
}

# ------------------------------------------------------------------------------
# 4. 构建
# ------------------------------------------------------------------------------
build_app() {
  step "build" "写入版本并构建 release"
  ORIGINAL_PUBSPEC="$(cat "${PUBSPEC_FILE}")"
  write_pubspec_version
  ok "pubspec.yaml → version: ${TARGET_VERSION}+${TARGET_BUILD}"

  info "执行 flutter build macos --release（可能需要几分钟）..."
  local log="/tmp/tvbox_release_build.log"
  if ! "${FLUTTER_BIN}" build macos --release \
      --build-name="${TARGET_VERSION}" --build-number="${TARGET_BUILD}" > "${log}" 2>&1; then
    tail -n 40 "${log}" >&2
    die build "flutter build 失败（完整日志 ${log}）"
  fi

  local app="${PROJECT_ROOT}/build/macos/Build/Products/Release/${APP_NAME}.app"
  [[ -d "${app}" ]] || die build "构建产物不存在: ${app}"

  local plist="${app}/Contents/Info.plist"
  local built_ver
  built_ver="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${plist}" 2>/dev/null || true)"
  [[ "${built_ver}" == "${TARGET_VERSION}" ]] \
    || die build "产物版本 ${built_ver:-?} 与目标 ${TARGET_VERSION} 不一致"

  local size
  size="$(du -sh "${app}" | awk '{print $1}')"
  BUILD_OK=true
  ok "构建完成: ${app} (${size}，版本 ${built_ver})"
}

# ------------------------------------------------------------------------------
# 5. 打包 DMG
# ------------------------------------------------------------------------------
package_dmg() {
  step "package" "生成 DMG 与 SHA256"
  local app="${PROJECT_ROOT}/build/macos/Build/Products/Release/${APP_NAME}.app"
  local dmg="${DIST_DIR}/V8TV-macos-${TAG_NAME}.dmg"
  local staging="${PROJECT_ROOT}/build/dmg_staging"
  local app_link="/Applications"
  mkdir -p "${DIST_DIR}"
  rm -rf "${staging}" "${dmg}" "${dmg}.sha256"
  mkdir -p "${staging}"
  ditto "${app}" "${staging}/${DISPLAY_APP_NAME}.app"

  local made=false
  if command -v create-dmg >/dev/null 2>&1; then
    info "尝试 create-dmg（60s 超时）..."
    # 注意：staging 里不要预先放 Applications 软链——create-dmg 的
    # --app-drop-link 会自己在挂载卷里创建它，预放会导致 "File exists" 失败。
    if timeout 60 create-dmg \
        --volname "V8视听 ${TARGET_VERSION}" \
        --window-pos 200 120 --window-size 660 420 \
        --icon-size 100 \
        --icon "${DISPLAY_APP_NAME}.app" 160 190 \
        --app-drop-link 480 190 \
        --no-internet-enable \
        "${dmg}" "${staging}" > /tmp/tvbox_release_dmg.log 2>&1; then
      made=true
      ok "create-dmg 完成"
    else
      warn "create-dmg 失败/超时，回退 hdiutil"
      tail -n 5 /tmp/tvbox_release_dmg.log 2>/dev/null | sed 's/^/    /' || true
      rm -f "${dmg}" "${DIST_DIR}"/rw.*."$(basename "${dmg}")" 2>/dev/null || true
      # create-dmg 失败时可能遗留挂载卷，尽量卸载
      local vol
      for vol in /Volumes/dmg.*; do
        if [[ -d "${vol}" && -f "${vol}/${DISPLAY_APP_NAME}.app/Contents/Info.plist" ]]; then
          hdiutil detach "${vol}" >/dev/null 2>&1 || true
        fi
      done
    fi
  fi

  if [[ "${made}" == false ]]; then
    info "hdiutil create -srcfolder ..."
    ln -s "${app_link}" "${staging}/Applications"
    hdiutil create -srcfolder "${staging}" -volname "V8视听 ${TARGET_VERSION}" \
      -format UDZO -ov "${dmg}" > /tmp/tvbox_release_hdiutil.log 2>&1 \
      || { tail -n 20 /tmp/tvbox_release_hdiutil.log >&2; die package "DMG 创建失败"; }
    ok "hdiutil 完成"
  fi

  [[ -s "${dmg}" ]] || die package "DMG 为空: ${dmg}"
  (cd "${DIST_DIR}" && shasum -a 256 "$(basename "${dmg}")" > "$(basename "${dmg}").sha256")
  local sha
  sha="$(awk '{print $1}' "${dmg}.sha256")"
  ok "DMG: ${dmg} ($(du -h "${dmg}" | awk '{print $1}'))"
  ok "SHA256: ${sha}"
}

# ------------------------------------------------------------------------------
# 6. 部署到 /Applications
# ------------------------------------------------------------------------------
deploy_local() {
  if [[ "${NO_DEPLOY}" == true ]]; then
    warn "已跳过本机部署 (--no-deploy)"
    return 0
  fi
  step "deploy" "部署到 ${TARGET_APP}"

  # 防呆：只能操作预期的绝对路径
  case "${TARGET_APP}" in
    "${INSTALL_DIR}/${DISPLAY_APP_NAME}.app") ;;
    *) die deploy "部署目标路径异常: ${TARGET_APP}" ;;
  esac
  [[ -d "${INSTALL_DIR}" ]] || die deploy "安装目录不存在: ${INSTALL_DIR}"

  local app="${PROJECT_ROOT}/build/macos/Build/Products/Release/${APP_NAME}.app"
  local marker="/Contents/MacOS/${APP_NAME}"

  # 停止旧实例（同时覆盖旧版 /Applications/V8TV.app 与新版 /Applications/V8视听.app）
  local pids
  pids="$(pgrep -f "${marker}" || true)"
  if [[ -n "${pids}" ]]; then
    info "停止旧实例: $(echo ${pids} | tr '\n' ' ')"
    for pid in ${pids}; do kill -TERM "${pid}" 2>/dev/null || true; done
    local waited=0
    while [[ "${waited}" -lt 8 ]]; do
      if ! pgrep -f "${marker}" >/dev/null 2>&1; then break; fi
      sleep 1; waited=$((waited + 1))
    done
    if pgrep -f "${marker}" >/dev/null 2>&1; then
      warn "旧实例 8s 未退出，升级 SIGKILL"
      pids="$(pgrep -f "${marker}" || true)"
      for pid in ${pids}; do kill -KILL "${pid}" 2>/dev/null || true; done
      sleep 1
    fi
    ok "旧实例已退出"
  else
    ok "无运行中的旧实例"
  fi

  # 清理旧名称 /Applications/V8TV.app（避免 Launchpad 出现双图标）
  if [[ -e "${LEGACY_TARGET_APP}" && "${LEGACY_TARGET_APP}" != "${TARGET_APP}" ]]; then
    rm -rf "${LEGACY_TARGET_APP}" || warn "未能删除旧 ${LEGACY_TARGET_APP}"
    ok "已移除旧包 ${LEGACY_TARGET_APP}"
  fi

  # 替换
  if [[ -e "${TARGET_APP}" ]]; then
    rm -rf "${TARGET_APP}" || die deploy "无法删除旧 ${TARGET_APP}（权限？）"
  fi
  ditto "${app}" "${TARGET_APP}" || die deploy "ditto 复制失败"
  if [[ ! -x "${TARGET_APP}/Contents/MacOS/${APP_NAME}" ]]; then
    die deploy "安装后缺少可执行文件"
  fi

  # 校验签名
  codesign --verify --deep --strict "${TARGET_APP}" \
    || die deploy "安装后的应用签名校验失败"
  ok "签名校验通过（ad-hoc）"

  # 清理隔离属性并刷新 macOS 图标缓存（确保桌面与程序坞立即更新为最新图标）
  xattr -dr com.apple.quarantine "${TARGET_APP}" 2>/dev/null || true
  touch "${TARGET_APP}" 2>/dev/null || true
  local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [[ -x "${lsregister}" ]]; then
    "${lsregister}" -f "${TARGET_APP}" >/dev/null 2>&1 || true
  fi

  # 幂等迁移旧沙盒容器数据（com.v8tv.app -> com.v8en.tv），保留旧目录不删作为备份
  local old_container="${HOME}/Library/Containers/com.v8tv.app/Data/Library"
  local new_container="${HOME}/Library/Containers/${BUNDLE_ID}/Data/Library"
  if [[ -d "${old_container}/Application Support/com.v8tv.app/V8TV" && ! -f "${new_container}/Application Support/${BUNDLE_ID}/V8TV/v8tv_catalog.db" ]]; then
    info "检测到旧版 com.v8tv.app 本地数据，正在无损迁移至 ${BUNDLE_ID}..."
    mkdir -p "${new_container}/Application Support/${BUNDLE_ID}" "${new_container}/Preferences"
    ditto "${old_container}/Application Support/com.v8tv.app/V8TV" "${new_container}/Application Support/${BUNDLE_ID}/V8TV" \
      && ok "已迁移本地索引、海报缓存与离线下载数据"
    if [[ -f "${old_container}/Preferences/com.v8tv.app.plist" && ! -f "${new_container}/Preferences/${BUNDLE_ID}.plist" ]]; then
      cp -p "${old_container}/Preferences/com.v8tv.app.plist" "${new_container}/Preferences/${BUNDLE_ID}.plist" \
        && ok "已迁移源配置、搜索历史与播放进度"
    fi
  fi

  # 刷新 Dock 图标缓存并启动
  killall Dock 2>/dev/null || true
  sleep 1
  open "${TARGET_APP}" || warn "已安装但未能自动启动（可手动打开 ${TARGET_APP}）"
  ok "已部署并启动: ${TARGET_APP}（版本 $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${TARGET_APP}/Contents/Info.plist" 2>/dev/null || echo '?')）"
}

# ------------------------------------------------------------------------------
# 7. Release Notes / CHANGELOG / 提交
# ------------------------------------------------------------------------------
write_notes_file() {
  NOTES_FILE="$(mktemp)"
  local last_tag
  last_tag="$(git describe --tags --abbrev=0 2>/dev/null || true)"
  local today
  today="$(date +%Y-%m-%d)"
  {
    echo "## ${TAG_NAME} - ${today}"
    echo
    echo "### 提交变更"
    if [[ -n "${last_tag}" ]]; then
      git log "${last_tag}..HEAD" --pretty=format:'- %s (%h)' --reverse \
        | grep -vE '^- (chore\(release\)|docs\(changelog\)):' || true
    else
      git log -n 30 --pretty=format:'- %s (%h)' --reverse \
        | grep -vE '^- (chore\(release\)|docs\(changelog\)):' || true
    fi
    echo
    echo
    echo "### 安装包"
    echo "- \`V8TV-macos-${TAG_NAME}.dmg\`（macOS 10.15+，universal x86_64/arm64）"
    echo "- 首次打开如提示未验证开发者：右键 → 打开"
    echo
  } > "${NOTES_FILE}"
}

update_changelog() {
  local cl="${PROJECT_ROOT}/CHANGELOG.md"
  if [[ ! -f "${cl}" ]]; then
    printf '# Changelog\n\nAll notable changes to this project are documented in this file.\n\n' > "${cl}"
  fi
  local tmp
  tmp="$(mktemp)"
  # 在第一个二级标题之前插入本次记录
  awk -v notes="${NOTES_FILE}" '
    BEGIN { inserted = 0 }
    /^## / && !inserted {
      while ((getline line < notes) > 0) print line
      inserted = 1
    }
    { print }
    END {
      if (!inserted) {
        while ((getline line < notes) > 0) print line
      }
    }
  ' "${cl}" > "${tmp}"
  mv "${tmp}" "${cl}"
}

commit_and_tag() {
  step "git" "提交版本变更并创建附注 tag ${TAG_NAME}"
  write_notes_file

  if [[ -f "${PROJECT_ROOT}/CHANGELOG.md" ]]; then
    CHANGELOG_EXISTED=true
  fi
  if [[ "${NO_CHANGELOG}" == false ]]; then
    update_changelog
    ok "CHANGELOG.md 已更新"
  else
    warn "已跳过 CHANGELOG (--no-changelog)"
  fi

  git add "${PUBSPEC_FILE}"
  if [[ "${NO_CHANGELOG}" == false && -f "${PROJECT_ROOT}/CHANGELOG.md" ]]; then
    git add "${PROJECT_ROOT}/CHANGELOG.md"
  fi
  if ! git diff --cached --quiet; then
    git commit -m "chore(release): bump version to ${TAG_NAME}" >/dev/null
    VERSION_COMMITTED=true
    ok "已提交: chore(release): bump version to ${TAG_NAME}"
  else
    warn "无版本/CHANGELOG 变更可提交"
    VERSION_COMMITTED=true
  fi

  if git rev-parse -q --verify "refs/tags/${TAG_NAME}" >/dev/null 2>&1; then
    die git "tag ${TAG_NAME} 已存在"
  fi
  git tag -a "${TAG_NAME}" -F "${NOTES_FILE}" || die git "创建 tag 失败"
  ok "已创建附注 tag ${TAG_NAME}"
}

# ------------------------------------------------------------------------------
# 8. 推送（直连 → proxy_profile → 本地代理端口 → SSH）
# ------------------------------------------------------------------------------
git_push_with() {
  # $1 = label, 其余为 argv
  local label="$1"; shift
  if "$@" >/tmp/tvbox_release_push.log 2>&1; then
    ok "推送成功（${label}）"
    return 0
  fi
  warn "推送失败（${label}）: $(tail -n 1 /tmp/tvbox_release_push.log 2>/dev/null)"
  return 1
}

push_all() {
  if [[ "${NO_PUSH}" == true ]]; then
    warn "已跳过推送 (--no-push)；本地已提交并打 tag ${TAG_NAME}"
    return 0
  fi
  step "push" "推送分支与 tag 到 origin"
  local branch
  branch="$(git branch --show-current)"
  [[ -n "${branch}" ]] || die push "无法确定当前分支"

  local pushed=false

  # 1) 直连
  if git_push_with "直连" git push origin "${branch}" && git_push_with "直连" git push origin "${TAG_NAME}"; then
    pushed=true
  fi

  # 2) ~/.proxy_profile
  if [[ "${pushed}" == false && -f "${HOME}/.proxy_profile" ]]; then
    set +u
    # shellcheck disable=SC1090
    source "${HOME}/.proxy_profile" >/dev/null 2>&1 || true
    set -u
    if git_push_with "proxy_profile" git push origin "${branch}" && git_push_with "proxy_profile" git push origin "${TAG_NAME}"; then
      pushed=true
    fi
    if [[ "${pushed}" == false ]]; then
      unset http_proxy https_proxy all_proxy no_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY 2>/dev/null || true
    fi
  fi

  # 3) 本地代理端口
  if [[ "${pushed}" == false ]]; then
    local port
    for port in 7897 7890 6160 10808 1080; do
      if nc -z -w 1 127.0.0.1 "${port}" >/dev/null 2>&1; then
        info "尝试代理端口 ${port}"
        export https_proxy="http://127.0.0.1:${port}" http_proxy="http://127.0.0.1:${port}"
        export HTTP_PROXY="${http_proxy}" HTTPS_PROXY="${https_proxy}" NO_PROXY="localhost,127.0.0.1"
        if git_push_with "代理:${port}" git push origin "${branch}" && git_push_with "代理:${port}" git push origin "${TAG_NAME}"; then
          pushed=true
          break
        fi
        unset https_proxy http_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY
      fi
    done
  fi

  # 4) SSH 回退（不改写 origin 配置）
  if [[ "${pushed}" == false ]]; then
    local ssh_url
    ssh_url="$(ssh_url_from_origin || true)"
    if [[ -n "${ssh_url}" ]]; then
      info "尝试 SSH: ${ssh_url}"
      if timeout 120 git push "${ssh_url}" "${branch}" >/tmp/tvbox_release_push.log 2>&1 \
         && timeout 120 git push "${ssh_url}" "${TAG_NAME}" >>/tmp/tvbox_release_push.log 2>&1; then
        ok "推送成功（SSH）"
        pushed=true
      else
        warn "推送失败（SSH）: $(tail -n 1 /tmp/tvbox_release_push.log 2>/dev/null)"
      fi
    fi
  fi

  if [[ "${pushed}" == false ]]; then
    echo -e "\n${YELLOW}推送全部方式均失败。本地提交与 tag 已保留，可稍后手工执行：${NC}" >&2
    echo "  git push origin ${branch}" >&2
    echo "  git push origin ${TAG_NAME}" >&2
    die push "无法推送到远程仓库"
  fi
}

# ------------------------------------------------------------------------------
# 9. GitHub Release
# ------------------------------------------------------------------------------
create_release() {
  if [[ "${NO_PUSH}" == true || "${NO_RELEASE}" == true ]]; then
    warn "已跳过 GitHub Release (--no-push/--no-release)"
    return 0
  fi
  step "release" "创建 GitHub Release ${TAG_NAME}"
  if ! command -v gh >/dev/null 2>&1; then
    warn "未安装 gh，跳过 GitHub Release（可手动在网页创建）"
    return 0
  fi
  if ! gh auth status >/dev/null 2>&1; then
    warn "gh 未登录，跳过 GitHub Release（运行 gh auth login 后可重试）"
    return 0
  fi

  local dmg="${DIST_DIR}/V8TV-macos-${TAG_NAME}.dmg"
  local assets=()
  if [[ -f "${dmg}" ]]; then assets+=("${dmg}"); fi
  if [[ -f "${dmg}.sha256" ]]; then assets+=("${dmg}.sha256"); fi
  if [[ ${#assets[@]} -eq 0 ]]; then
    warn "未找到 DMG/SHA256，Release 将不含附件"
  fi

  local out
  if out="$(gh release create "${TAG_NAME}" "${assets[@]}" \
      --title "V8 视听 ${TAG_NAME}" --notes-file "${NOTES_FILE}" --verify-tag 2>&1)"; then
    ok "Release 已创建: ${out}"
    RELEASE_URL="${out}"
  else
    warn "gh release create 失败: ${out}"
    echo -e "  可稍后手工执行: gh release create ${TAG_NAME} ${assets[*]} --title \"V8 视听 ${TAG_NAME}\" --notes-file ${NOTES_FILE}" >&2
  fi
}

# ------------------------------------------------------------------------------
# 10. 总结
# ------------------------------------------------------------------------------
summary() {
  local dmg="${DIST_DIR}/V8TV-macos-${TAG_NAME}.dmg"
  local sha="?"
  if [[ -f "${dmg}.sha256" ]]; then sha="$(awk '{print $1}' "${dmg}.sha256")"; fi
  echo
  echo -e "${BOLD}${GREEN}════════════════ 发布完成 ════════════════${NC}"
  echo -e "  版本:      ${TARGET_VERSION}+${TARGET_BUILD}"
  echo -e "  Tag:       ${TAG_NAME}"
  echo -e "  提交:      $(git rev-parse --short HEAD) $(git log -1 --pretty=format:'%s')"
  echo -e "  DMG:       ${dmg}"
  echo -e "  SHA256:    ${sha}"
  if [[ "${NO_DEPLOY}" == false ]]; then echo -e "  已安装:    ${TARGET_APP}"; fi
  if [[ -n "${RELEASE_URL:-}" ]]; then echo -e "  Release:   ${RELEASE_URL}"; fi
  echo -e "${BOLD}${GREEN}═════════════════════════════════════════${NC}"
}

# ------------------------------------------------------------------------------
# main
# ------------------------------------------------------------------------------
main() {
  preflight
  show_plan
  confirm_or_exit

  if [[ "${ALLOW_DIRTY}" == true ]]; then
    # --dirty 场景：先提交，避免构建后 git 状态混乱
    if [[ -n "$(git status --porcelain)" ]]; then
      step "dirty" "提交当前工作区改动"
      git add -A
      git commit -m "chore(release): pre-release workspace snapshot" >/dev/null || true
      ok "已提交"
    fi
  fi

  run_gates
  build_app
  package_dmg
  deploy_local
  commit_and_tag
  push_all
  create_release
  summary
}

# 允许被 source 做单测（BASH_SOURCE[0] != $0 时不执行 main）
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
