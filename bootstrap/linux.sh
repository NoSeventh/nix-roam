#!/usr/bin/env bash
# Linux / WSL2 安装流程。推荐从 bootstrap/bootstrap.sh 进入。
set -euo pipefail

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

CHECK_ONLY=false
CREATE_USER=false
GRANT_ADMIN=false
WSL_DEFAULT=false
CONFIGURE_DAEMON=false
entry_args=("$@")
while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      echo '用法：bash bootstrap/bootstrap.sh [--check] [--configure-daemon] [--create-user [--grant-admin] [--wsl-default]] [x86_64-linux|aarch64-linux]'
      exit 0 ;;
    --check) CHECK_ONLY=true ;;
    --create-user) CREATE_USER=true ;;
    --grant-admin) GRANT_ADMIN=true ;;
    --wsl-default) WSL_DEFAULT=true ;;
    --configure-daemon) CONFIGURE_DAEMON=true ;;
    -*) echo "错误：未知选项 $1，请用 --help 查看用法。" >&2; exit 2 ;;
    *) break ;;
  esac
  shift
done
[ "$#" -le 1 ] || { echo '错误：参数过多，请用 --help 查看用法。' >&2; exit 2; }
if [ "$CREATE_USER" = false ] && { [ "$GRANT_ADMIN" = true ] || [ "$WSL_DEFAULT" = true ]; }; then
  echo '错误：--grant-admin 和 --wsl-default 仅限与 --create-user 一起使用。' >&2
  exit 2
fi

# 平台守卫
if [ "$(uname -s)" != Linux ] || [ -e /etc/NIXOS ]; then
  echo "错误：主线仅支持普通 Linux 和 WSL2，旧版配置见 archive/multi-platform。" >&2
  exit 1
fi

# WSL 版本
#     WSL1 无 systemd 且 syscall 覆盖不全，Nix 要求 WSL2；WSL2 内核名带 microsoft-standard 标记。
platform=Linux
case "$(uname -r)" in
  *microsoft-standard*|*Microsoft-standard*) platform=WSL2 ;;
  *[Mm]icrosoft*)
    echo "错误：检测到 WSL1（内核 $(uname -r)）。请先在 Windows 侧执行 wsl --set-version <发行版> 2 升级到 WSL2 后重试。" >&2
    exit 1
    ;;
esac

# --- 默认 target 按架构 ---
#     standalone 输出名即系统名（flake.nix 的 homeConfigurations.x86_64-linux / aarch64-linux），
#     不随用户名变化；默认 target 按本机架构选择，显式传参必须与本机架构一致（fail-loud）。
case "$(uname -m)" in
  x86_64)        DEFAULT_TARGET="x86_64-linux" ;;
  aarch64|arm64) DEFAULT_TARGET="aarch64-linux" ;;
  *)
    echo "错误：架构 $(uname -m) 没有对应的 flake 输出（standalone Linux 仅提供 x86_64-linux / aarch64-linux）。" >&2
    exit 1
    ;;
esac
FLAKE_TARGET="${1:-$DEFAULT_TARGET}"
if [ "$FLAKE_TARGET" != "$DEFAULT_TARGET" ]; then
  echo "错误：target ${FLAKE_TARGET} 与本机架构不符（$(uname -m) 对应 ${DEFAULT_TARGET}；" >&2
  echo "      standalone Linux 仅 x86_64-linux / aarch64-linux 两个输出，switch 必须在本机架构上运行）。" >&2
  exit 1
fi

# 兼容单独下载的旧 linux.sh 入口。仓库获取与旧克隆识别集中到 bootstrap.sh。
REPO_ROOT=''
if [ -n "${BASH_SOURCE[0]:-}" ]; then
  REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fi
if [ -z "$REPO_ROOT" ] || [ ! -f "$REPO_ROOT/flake.nix" ] || [ ! -f "$REPO_ROOT/bootstrap/linux.sh" ]; then
  if [ "$CHECK_ONLY" = true ]; then
    echo '错误：请在仓库内运行 bash bootstrap/bootstrap.sh --check。' >&2
    exit 1
  fi
  launcher="$(curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/bootstrap.sh)"
  exec bash -c "$launcher" bootstrap.sh "${entry_args[@]+"${entry_args[@]}"}"
fi
cd "$REPO_ROOT"

# 两个兼容远程入口都须先取得完整仓库。
# shellcheck source=/dev/null
source "$REPO_ROOT/bootstrap/user.sh"
# shellcheck source=/dev/null
source "$REPO_ROOT/bootstrap/nix.sh"
# shellcheck source=/dev/null
source "$REPO_ROOT/packages/roam/lifecycle.sh"
# shellcheck source=/dev/null
source "$REPO_ROOT/packages/roam/backup.sh"

[ -f flake.lock ] || { echo '错误：缺少 flake.lock，请检查仓库是否完整。' >&2; exit 1; }
# 预检及首次安装前无需 jq 或 Git。拿到激活产物后再用锁定的 jq 核对。
for cmd in id sed grep df date mkdir tee cat stat readlink sha256sum rmdir mktemp find; do
  have "$cmd" || { echo "错误：引导需要 $cmd，请先准备基本命令。" >&2; exit 1; }
done
meta_field() {
  local value
  value="$(sed -n 's/.*"'"$1"'":[[:space:]]*"\([^"]*\)".*/\1/p' meta.json)" || return 1
  if [ -z "$value" ] || [[ "$value" = *$'\n'* ]]; then
    echo "错误：无法从 meta.json 提取唯一非空的 $1 字符串。" >&2
    return 1
  fi
  printf '%s\n' "$value"
}
FLAKE_USER="$(meta_field username)"
TRUSTED_SUBSTITUTERS="$(meta_field substituters)"
CACHIX_PUBLIC_KEY="$(meta_field nixCommunityCachixKey)"
CURRENT_USER="$(PATH="$(bootstrap_host_path)" command id -un)"
EXPECTED_HOME="/home/$FLAKE_USER"
if grep -q '"homeDirectory"' meta.json; then EXPECTED_HOME="$(meta_field homeDirectory)"; fi
if ! [[ "$EXPECTED_HOME" =~ ^(/[a-zA-Z0-9_@.+-]+)+$ ]] ||
   [[ "$EXPECTED_HOME/" = */./* || "$EXPECTED_HOME/" = */../* ]]; then
  echo '错误：目标家目录必须是无空格的绝对目录，不能含 . 或 .. 路径段。' >&2
  exit 1
fi
if [ "$CURRENT_USER" = "$FLAKE_USER" ] && [ "$HOME" != "$EXPECTED_HOME" ]; then
  echo "错误：当前 HOME 为 $HOME，flake.nix 的目标家目录为 $EXPECTED_HOME。请检查登录环境。" >&2
  exit 1
fi

if [ "$WSL_DEFAULT" = true ] && [ "$platform" != WSL2 ]; then
  echo '错误：--wsl-default 仅适用于 WSL2。' >&2
  exit 2
fi
validate_user_request
life_init "$FLAKE_TARGET"
life_check_inputs
# Nix itself can open nix.conf during the first store probe. Validate the
# login user's files before that probe, including on repeat installations.
if [ "$CREATE_USER" = false ]; then
  check_nix_files
fi

# 当前 shell 可能还没有加载用户或 daemon 的 profile。
for nix_bin in "$HOME/.nix-profile/bin" /nix/var/nix/profiles/default/bin; do
  if ! have nix && [ -x "$nix_bin/nix" ]; then export PATH="$nix_bin:$PATH"; fi
done
mode="$(detect_install_mode)"
DOTFILES=("$HOME/.gitconfig" "$HOME/.ssh/config" "$HOME/.profile")
if [ "$CHECK_ONLY" = true ]; then
  rc=0
  printf '系统        %s %s (%s)\n' "$platform" "$(uname -r)" "$(uname -m)"
  printf '目标        %s\n用户        %s（配置 %s）\n' "$FLAKE_TARGET" "$CURRENT_USER" "$FLAKE_USER"
  printf '家目录      %s\n' "$HOME"
  printf '安装模式    %s\n' "$mode"
  if [ "$mode" = auto ]; then echo '            安装时验证 sudo，成功使用 multi，否则使用 single。'; fi
  for cmd in nix home-manager curl; do
    printf '%-12s %s\n' "$cmd" "$(command -v "$cmd" || echo '未找到')"
  done
  for cmd in sudo su; do
    printf '%-12s %s\n' "$cmd" "$(PATH="$(bootstrap_host_path)" type -P "$cmd" || echo '未找到')"
  done
  if [ -d /run/systemd/system ]; then echo 'systemd     可用'; else echo 'systemd     未检测到'; fi
  if [ -d /nix ]; then df -h /nix; else df -h /; fi
  if [ -f "local.$FLAKE_TARGET.json" ]; then
    echo "选配        local.$FLAKE_TARGET.json"
  else
    echo '选配        默认 CLI'
  fi
  for f in "${DOTFILES[@]}"; do
    if [ -f "$f" ] && [ ! -L "$f" ]; then echo "待备份      $f"; fi
  done
  if [ "$CREATE_USER" = true ]; then
    echo "计划建号    $FLAKE_USER ($EXPECTED_HOME)，管理组=$GRANT_ADMIN，WSL 默认账号=$WSL_DEFAULT"
    echo '建号后将以新用户重新检查安装条件。'
    exit 0
  fi
  if have nix; then
    echo '复用已有 Nix，正式安装时再验证 store 连接。'
    if [ "$mode" = multi ]; then echo "允许补充 daemon 缓存信任：$CONFIGURE_DAEMON"; fi
  fi
  check_install_requirements "$mode" || rc=1
  if [ "$rc" = 0 ]; then echo '本地预检通过。未检查网络、密码或实际构建。'; fi
  exit "$rc"
fi

TS="$(date +%Y%m%d-%H%M%S)"
LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam"
LOG_FILE="$(life_new_log "$LOG_DIR" linux "$TS")"
exec > >(tee >(life_redact >> "$LOG_FILE")) 2>&1
log "运行日志：$LOG_FILE"

# 失败时只恢复本次移动的普通文件。已被占用的路径（包括悬空链接）留给用户核对。
restore_dotfiles() {
  local rc=$? f backup
  trap - EXIT HUP INT TERM
  for f in "${moved[@]+"${moved[@]}"}"; do
    backup="$f.bak-$TS"
    [ -f "$backup" ] && [ ! -L "$backup" ] || continue
    if [ ! -e "$f" ] && [ ! -L "$f" ] && mv -nT -- "$backup" "$f" && [ ! -e "$backup" ]; then
      echo "已恢复 $f" >&2
    else
      echo "未覆盖 $f，原文件保留在 $backup" >&2
    fi
  done
  life_unlock
  echo "安装未完成，请检查 $LOG_FILE 及 Home Manager 世代。" >&2
  exit "$rc"
}

# 各步骤直接调用，保留 errexit 和备份期间的 EXIT 恢复。
if [ "$CREATE_USER" = true ]; then prepare_user "$mode"; fi
confirm_install_mode "$mode"
life_lock
check_nix_files
life_before_install
install_nix
configure_cache
configure_github_token
enable_flakes

# 先取得 CLI 和完整的激活产物。保留 HM switch 的世代注册和冲突检查。
log "5/7 准备 Home Manager"
export PATH="$HOME/.nix-profile/bin:$PATH"
home_ref="path:./.#homeConfigurations.${FLAKE_TARGET}"
if ! have home-manager; then
  nix profile add --no-update-lock-file "$home_ref.config.programs.home-manager.package" || {
    rc=$?
    echo "Home Manager 安装失败，尚未移动用户文件。日志 $LOG_FILE" >&2
    exit "$rc"
  }
fi
have home-manager || { echo "错误：home-manager 安装失败。" >&2; exit 1; }

log "6/7 构建 $FLAKE_TARGET（尚未移动用户文件）"
activation="$(nix build --no-link --no-update-lock-file --print-out-paths "$home_ref.activationPackage")" || {
  rc=$?
  echo "构建失败，尚未移动用户文件。日志 $LOG_FILE" >&2
  exit "$rc"
}

# 使用构建结果里的工具备份和自检，避免依赖宿主 mv -nT 或固定的 /bin/bash。
profile_bin="$activation/home-path/bin"
for cmd in jq mv bash env; do
  [ -x "$profile_bin/$cmd" ] || { echo "错误：构建产物缺少 $cmd。" >&2; exit 1; }
done
export PATH="$profile_bin:$PATH"
jq -se --arg name "$FLAKE_USER" --arg home "$EXPECTED_HOME" --arg caches "$TRUSTED_SUBSTITUTERS" \
  --arg key "$CACHIX_PUBLIC_KEY" '
    length == 1 and (.[0] | .username == $name and (.homeDirectory // ("/home/" + .username)) == $home
    and .substituters == $caches and .nixCommunityCachixKey == $key)
  ' meta.json >/dev/null || { echo '错误：meta.json 与引导参数不一致，未移动用户配置。' >&2; exit 1; }

backup_finish_initial "$activation"
log "7/7 备份并激活 $FLAKE_TARGET"
moved=()
trap restore_dotfiles EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
for f in "${DOTFILES[@]}"; do
  [ -f "$f" ] && [ ! -L "$f" ] || continue
  life_plain "$f"
  backup="$f.bak-$TS"
  if [ -e "$backup" ] || [ -L "$backup" ]; then
    echo "错误：备份已存在 $backup，未覆盖。" >&2
    exit 1
  fi
  moved+=("$f")
  mv -nT -- "$f" "$backup"
  [ ! -e "$f" ] || { echo "错误：无法备份 $f。" >&2; exit 1; }
  echo "已备份 $f 到 $backup"
done
# Reinstallation can encounter the first install's .backup files.
hm_suffix=backup
for receipt in "$LOG_DIR"/transactions/uninstall-complete.*; do
  if [ -d "$receipt" ]; then hm_suffix="backup-$TS"; break; fi
done
home-manager switch -b "$hm_suffix" --flake "path:./.#${FLAKE_TARGET}"
trap - EXIT HUP INT TERM
trap life_unlock EXIT
backup_after_install "$activation"

# 激活后自检（fail-loud）：HM 接管 bash 登录链后，单用户安装在用户 dotfile 里写下的
# PATH 钩子会随之失效 —— session.nix 的 home.sessionPath 负责补上；此处用
# 干净环境起一个 bash 登录 shell 验证 nix 仍可用，防止同类回归静默通过。
# （zsh/fish 走 rc 追加段、仅交互会话生效，非交互登录链测不了，不在本检查范围。）
if ! env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" TERM="${TERM:-xterm}" \
     "$profile_bin/bash" -lc 'command -v nix >/dev/null 2>&1'; then
  echo "错误：激活后新 bash 登录 shell 的 PATH 中找不到 nix。" >&2
  echo "      检查 home/session.nix 的 home.sessionPath 是否包含 ~/.nix-profile/bin。" >&2
  exit 1
fi
echo "    自检通过：干净 bash 登录 shell 中 nix 可用（PATH 钩子在 HM 接管 dotfile 后仍有效）"

cat <<EOF

完成。请打开新 shell（或 exec bash -l）以加载新环境。

  · 首次激活已完成，无需再次 switch。
  · ~/.bashrc 原地保留并在末尾追加了 nix-roam 加载段（托管内容位于 ~/.config/nix-roam/bashrc）。
  · 核对日志中的 .bak-$TS 及 Home Manager 创建的 .$hm_suffix 文件，按需合并原 SSH 主机配置。
  · 使用 zsh 或 fish 时请重开交互终端。fish 无 bass 时仅加入 profile 路径。
  · 日常维护：cd "$REPO_ROOT" 后使用 roam status、roam module list 和 roam switch。
EOF
