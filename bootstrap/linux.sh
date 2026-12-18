#!/usr/bin/env bash
# Linux / WSL2 安装流程。推荐从 bootstrap/bootstrap.sh 进入。
set -euo pipefail

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# 合并 WSL 默认用户到 /etc/wsl.conf 的 [user] 段（输出到 stdout，不落盘）：
# 已有 [user] 段 → 在段头下插入/替换 default=<user> 并丢弃旧 default 行（其余段落与键原样保留）；
# 没有 [user] 段 → 文件末尾（空行分隔）追加；输入为空/不存在 → 只输出 [user] 段。
# 纯 bash 实现：精简发行版（含作者自己的 Fedora WSL）可能连 gawk 都没装，不假设 awk 存在。
wsl_conf_merge() {  # $1 = username, $2 = 输入文件（可为 /dev/null）
  local u="$1" in="$2" line inuser=0 wrote=0 nlines=0
  while IFS= read -r line || [ -n "$line" ]; do
    nlines=$((nlines + 1))
    if [[ "$line" =~ ^[[:space:]]*\[[^]]*\][[:space:]]*$ ]]; then
      if [ "${line//[[:space:]]/}" = "[user]" ]; then
        inuser=1; printf '%s\n' "$line"
        if [ "$wrote" -eq 0 ]; then printf 'default=%s\n' "$u"; wrote=1; fi
        continue
      fi
      inuser=0
    fi
    if [ "$inuser" -eq 1 ] && [[ "$line" =~ ^[[:space:]]*default[[:space:]]*= ]]; then
      continue
    fi
    printf '%s\n' "$line"
  done < "$in"
  if [ "$wrote" -eq 0 ]; then
    [ "$nlines" -eq 0 ] || printf '\n'
    printf '[user]\ndefault=%s\n' "$u"
  fi
}

# --- 提权前端（单用户安装的一次性 root 步骤用；见步骤 1）---
#     有 sudo → sudo（可能已缓存/免密）；无 sudo → 交互 su -c（输 root 密码）——
#     覆盖「登录用户合法但机器没装 sudo」的最小化发行版/WSL（如 Gentoo WSL）。
#     su 分支要求 stdin 是终端：bash <(curl …) 保留终端 stdin 可交互；curl|bash 等
#     非交互场景无从输密码，直接返回非零走调用方的 fail-loud 提示。
run_as_root() {  # $@ = 要以 root 执行的命令
  if have sudo; then
    sudo "$@"
  elif have su && [ -t 0 ]; then
    su_root "$@"
  else
    return 1
  fi
}
# su 封装：su -c 只收一个命令串，参数经 %q 逐个消毒再拼接。独立成函数是因为
# tests/bootstrap-helpers.sh 要绕开终端条件单独验证拼串（tty 门留在 run_as_root）。
# %q 对普通词只产生空格/& 等反斜杠转义（POSIX sh 兼容）；本路径不传控制字符，
# 不会触发 $'…' 形式。
su_root() {  # $@ = 同上
  local cmd
  printf -v cmd '%q ' "$@"
  su -c "$cmd"
}

case "${1:-}" in
  -h|--help)
    echo '用法：bash bootstrap/bootstrap.sh [--check] [x86_64-linux|aarch64-linux]'
    exit 0 ;;
esac
CHECK_ONLY=false
if [ "${1:-}" = --check ]; then CHECK_ONLY=true; shift; fi
[ "$#" -le 1 ] || { echo '错误：参数过多，请用 --help 查看用法。' >&2; exit 2; }

# --- 0. 平台守卫 ---
if [ "$(uname -s)" != Linux ] || [ -e /etc/NIXOS ]; then
  echo "错误：主线仅支持普通 Linux 和 WSL2，旧版配置见 archive/multi-platform。" >&2
  exit 1
fi

# --- 0.1 WSL1 守卫 ---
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
  exec bash -c "$launcher" bootstrap.sh "$@"
fi
cd "$REPO_ROOT"

[ -f flake.lock ] || { echo '错误：缺少 flake.lock，请检查仓库是否完整。' >&2; exit 1; }
# 引导阶段还不能假设有 jq。先检查三个字段，再进行任何写入。
FLAKE_USER="$(sed -n 's/.*"username": *"\([^"]*\)".*/\1/p' "$REPO_ROOT/meta.json" | head -n 1)"
[ -n "$FLAKE_USER" ] || { echo "错误：无法从 meta.json 解析 username（文件缺失或格式变化）。" >&2; exit 1; }
CURRENT_USER="$(id -un)"
EXPECTED_HOME="/home/$FLAKE_USER"
if [ "$CURRENT_USER" = "$FLAKE_USER" ] && [ "$HOME" != "$EXPECTED_HOME" ]; then
  echo "错误：当前 HOME 为 $HOME，flake.nix 的目标家目录为 $EXPECTED_HOME。请检查登录环境。" >&2
  exit 1
fi
TRUSTED_SUBSTITUTERS="$(sed -n 's/.*"substituters": *"\([^"]*\)".*/\1/p' "$REPO_ROOT/meta.json" | head -n 1)"
CACHIX_PUBLIC_KEY="$(sed -n 's/.*"nixCommunityCachixKey": *"\([^"]*\)".*/\1/p' "$REPO_ROOT/meta.json" | head -n 1)"
[ -n "$TRUSTED_SUBSTITUTERS" ] && [ -n "$CACHIX_PUBLIC_KEY" ] || { echo "错误：无法从 meta.json 解析 substituters / nixCommunityCachixKey（文件缺失或格式变化）。" >&2; exit 1; }

case "${NIX_INSTALL_MODE:-auto}" in
  auto|multi|single) ;;
  *) echo "错误：NIX_INSTALL_MODE 仅支持 multi / single / auto。" >&2; exit 1 ;;
esac

# --check 不运行 sudo、安装器或 Nix，连日志目录也不创建。
# 已装单用户 Nix 但尚未重开登录终端时，也应复用已有 profile。
if ! have nix && [ -x "$HOME/.nix-profile/bin/nix" ]; then
  export PATH="$HOME/.nix-profile/bin:$PATH"
fi
mode="${NIX_INSTALL_MODE:-auto}"
if [ "$mode" = auto ]; then
  if have nix && [ -S /nix/var/nix/daemon-socket/socket ]; then
    mode=multi
  elif have nix && [ -w /nix/store ]; then
    mode=single
  elif [ -d /run/systemd/system ] && have sudo; then
    mode=auto
  else
    mode=single
  fi
fi

DOTFILES=("$HOME/.bashrc" "$HOME/.gitconfig" "$HOME/.ssh/config" "$HOME/.profile")
if [ "$CHECK_ONLY" = true ]; then
  rc=0
  printf '系统        %s %s (%s)\n' "$platform" "$(uname -r)" "$(uname -m)"
  printf '目标        %s\n用户        %s（配置 %s）\n' "$FLAKE_TARGET" "$CURRENT_USER" "$FLAKE_USER"
  printf '家目录      %s\n' "$HOME"
  printf '安装模式    %s\n' "$mode"
  if [ "$mode" = auto ]; then echo '            安装时验证 sudo，成功使用 multi，否则使用 single。'; fi
  for cmd in nix home-manager curl sudo su; do
    printf '%-12s %s\n' "$cmd" "$(command -v "$cmd" || echo '未找到')"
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
  if [ "$CURRENT_USER" != "$FLAKE_USER" ]; then
    echo '错误：登录用户与 meta.json 不符。请换用户、修改 username 或在交互安装时选择建号。' >&2
    rc=1
  fi
  if [ "$mode" = multi ] && { [ ! -d /run/systemd/system ] || ! have sudo; }; then
    echo '错误：multi 需要 systemd 和 sudo。' >&2
    rc=1
  fi
  if ! have nix; then
    if ! have curl; then echo '错误：安装 Nix 需要 curl。' >&2; rc=1; fi
    if [ "$mode" = single ] && [ ! -w /nix ] && ! have sudo && { ! have su || [ ! -t 0 ]; }; then
      echo '错误：请先由管理员准备可写的 /nix，或在有提权能力的终端运行。' >&2
      rc=1
    fi
  fi
  if [ "$rc" = 0 ]; then echo '本地预检通过。未检查网络、密码或实际构建。'; fi
  exit "$rc"
fi

TS="$(date +%Y%m%d-%H%M%S)"
NIX_CONF="$HOME/.config/nix/nix.conf"
GITHUB_TOKEN_CONF="$HOME/.config/nix/github-access-tokens.conf"
LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/linux-$TS.log"
exec > >(tee -a "$LOG_FILE") 2>&1
log "运行日志：$LOG_FILE"

if [ "$CURRENT_USER" != "$FLAKE_USER" ]; then
  if id "$FLAKE_USER" >/dev/null 2>&1; then
    echo "错误：当前用户 ${CURRENT_USER} 与 meta.json 定义的 username ${FLAKE_USER} 不一致，且系统已存在用户 ${FLAKE_USER}（不改动既有账号）。" >&2
    echo "      请以 ${FLAKE_USER} 登录后重跑本脚本（root 可直接 su -l ${FLAKE_USER}；WSL 可从 Windows 侧 wsl -u ${FLAKE_USER} 进入），" >&2
    echo "      或编辑 meta.json 的 username 为 \"${CURRENT_USER}\"（单点定义）后重跑。" >&2
    exit 1
  fi
  IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
  PRIV_OK=0
  if [ "$IS_ROOT" -eq 1 ] || { have sudo && sudo -v 2>/dev/null; }; then PRIV_OK=1; fi
  if [ -t 0 ] && [ "$PRIV_OK" -eq 1 ]; then
    read -r -p "当前用户 ${CURRENT_USER} 与 meta.json 定义的 username ${FLAKE_USER} 不一致。创建系统用户 ${FLAKE_USER} 并以它继续安装？[y/N] " GUARD_ANSWER
    case "$GUARD_ANSWER" in
      y|Y)
        # root 直跑不加 sudo 前缀；非 root 借当前会话的 sudo 提权
        if [ "$IS_ROOT" -eq 1 ]; then SUDO=""; else SUDO="sudo"; fi
        echo "    创建用户 ${FLAKE_USER}（useradd -m，shell 用 bash）"
        $SUDO useradd -m -s "$(command -v bash)" "$FLAKE_USER" || { echo "错误：useradd ${FLAKE_USER} 失败。" >&2; exit 1; }
        # 提权组：Debian 系 sudo 组 / RHEL 系 wheel，都尝试（不存在的组跳过）；
        # 连 sudo 二进制都没有的机器上加组无意义，跳过并说明（届时走单用户安装）
        if have sudo; then
          $SUDO usermod -aG sudo  "$FLAKE_USER" 2>/dev/null || true
          $SUDO usermod -aG wheel "$FLAKE_USER" 2>/dev/null || true
          id -nG "$FLAKE_USER" | tr ' ' '\n' | grep -qx -e sudo -e wheel \
            || echo "    ⚠️ 未能把 ${FLAKE_USER} 加入 sudo/wheel 提权组（发行版差异）；多用户安装需要提权，请以该用户登录后自行加入再重跑。"
        else
          echo "    本机未安装 sudo：新用户将走单用户安装（无需提权；日后装 sudo 并加入 wheel/sudo 组可转多用户）"
        fi
        $SUDO passwd "$FLAKE_USER"  # 交互设置登录密码（登录与 sudo 提权都要用）
        # root 且无 sudo：预建 /nix 并属新用户（单用户安装的一次性 root 步骤，重跑时免管理员介入）
        if [ "$IS_ROOT" -eq 1 ] && ! have sudo && [ ! -d /nix ]; then
          mkdir -m 0755 /nix && chown "$FLAKE_USER:" /nix \
            && echo "    已预创建 /nix 并属 ${FLAKE_USER}（单用户安装前提）"
        fi
        # 仓库复制到新用户家目录（归其所有，日后可 git pull）；失败则退回当前副本（只读使用）
        NEW_HOME="$(getent passwd "$FLAKE_USER" 2>/dev/null | cut -d: -f6)"
        [ -n "$NEW_HOME" ] || NEW_HOME="/home/$FLAKE_USER"
        NEW_REPO=""
        if [ "$IS_ROOT" -eq 1 ]; then
          if cp -a "$REPO_ROOT" "$NEW_HOME/nix-roam" 2>/dev/null && chown -R "$FLAKE_USER:" "$NEW_HOME/nix-roam" 2>/dev/null; then
            NEW_REPO="$NEW_HOME/nix-roam"
          fi
        elif sudo -u "$FLAKE_USER" cp -a "$REPO_ROOT" "$NEW_HOME/nix-roam" 2>/dev/null; then
          NEW_REPO="$NEW_HOME/nix-roam"
        fi
        if [ -n "$NEW_REPO" ]; then
          echo "    仓库已复制到 ${NEW_REPO}（属 ${FLAKE_USER}，日常更新在其中进行）"
        else
          echo "    ⚠️ 复制仓库到 ${NEW_HOME} 失败，改用当前副本 ${REPO_ROOT}（只读使用；新用户日后请自行克隆）"
        fi
        # WSL：询问是否把新用户设为默认登录用户（/etc/wsl.conf 的 [user] 段）。
        #     合并而非覆盖：保留已有段落与键，仅增/换 default 一行；原文件带时间戳备份；
        #     写入失败只警告不中断安装（默认用户是便利项，不影响本次以新用户继续）。
        case "$(uname -r)" in
          *microsoft-standard*|*Microsoft-standard*)
            WSL_CONF="/etc/wsl.conf"
            read -r -p "    要把 ${FLAKE_USER} 设为 WSL 默认登录用户吗？（写入 ${WSL_CONF}，Windows 侧 wsl --shutdown 重开后生效）[Y/n] " WSL_ANSWER
            case "$WSL_ANSWER" in
              n|N)
                echo "    跳过。如需手动设置：在 ${WSL_CONF} 的 [user] 段加 default=${FLAKE_USER} 后 wsl --shutdown 重开。"
                ;;
              *)
                WSL_IN="$WSL_CONF"; [ -f "$WSL_CONF" ] || WSL_IN=/dev/null
                WSL_TMP="$(mktemp)"
                if wsl_conf_merge "$FLAKE_USER" "$WSL_IN" > "$WSL_TMP" 2>/dev/null \
                   && { [ ! -f "$WSL_CONF" ] || $SUDO cp -a "$WSL_CONF" "$WSL_CONF.bak-$TS"; } \
                   && $SUDO cp "$WSL_TMP" "$WSL_CONF"; then
                  rm -f "$WSL_TMP"
                  echo "    已写入 ${WSL_CONF}（原文件备份在 ${WSL_CONF}.bak-${TS}）；Windows 侧 wsl --shutdown 重开后默认以 ${FLAKE_USER} 进入。"
                else
                  rm -f "$WSL_TMP"
                  echo "    ⚠️ 写入 ${WSL_CONF} 失败，请手动在 [user] 段加 default=${FLAKE_USER} 后 wsl --shutdown 重开（安装继续）。"
                fi
                ;;
            esac
            ;;
        esac
        RERUN="${NEW_REPO:-$REPO_ROOT}/bootstrap/linux.sh"
        log "以 ${FLAKE_USER} 重跑本脚本（日志将切到该用户名下的新文件）…"
        if [ "$IS_ROOT" -eq 1 ]; then
          # root 切换用户。su 为主：PAM 栈是纯 pam_unix，WSL 里 logind/pam_systemd 异常时
          # 依然可用（实测 ArchLinux-WSL 上 runuser 的 session include system-login 会挂死），
          # 且 root 用 su 免密；多参数形式有 util-linux 怪癖，统一 -c 单串 + %q 消毒。
          RERUN_CMD="$(printf 'bash %q %q' "$RERUN" "$FLAKE_TARGET")"
          if have su; then
            exec su --login "$FLAKE_USER" -c "$RERUN_CMD"
          else
            exec runuser --login "$FLAKE_USER" -c "$RERUN_CMD"
          fi
        else
          exec sudo --login --user "$FLAKE_USER" -- bash "$RERUN" "$@"
        fi
        ;;
      *)
        echo "错误：已选择不创建用户。如需以 ${CURRENT_USER} 使用本仓库：" >&2
        echo "      编辑 meta.json 的 username 为 \"${CURRENT_USER}\"（单点定义），然后重新运行本脚本（target 按架构自动选择，无需传参）。" >&2
        exit 1
        ;;
    esac
  else
    echo "错误：当前用户 ${CURRENT_USER} 与 meta.json 定义的 username ${FLAKE_USER} 不一致（非交互终端，或既非 root 又无可用 sudo，无法询问建号）。" >&2
    echo "      如需以 ${CURRENT_USER} 使用本仓库：编辑 meta.json 的 username 为 \"${CURRENT_USER}\"（单点定义），" >&2
    echo "      然后重新运行本脚本（target 按架构自动选择，无需传参）；" >&2
    echo "      或由管理员创建用户 ${FLAKE_USER}（useradd -m）并以其登录重跑。" >&2
    exit 1
  fi
fi

if [ "$mode" = auto ]; then
  if sudo -v 2>/dev/null; then mode=multi; else mode=single; fi
fi
if [ "$mode" = multi ] && { [ ! -d /run/systemd/system ] || ! have sudo; }; then
  echo "错误：multi 模式需要 systemd 和 sudo，请核对已有 Nix 的安装模式。" >&2
  exit 1
fi
NIX_INSTALL_MODE="$mode"
log "目标 $FLAKE_TARGET，安装模式 $NIX_INSTALL_MODE"

# ---------------------------------------------------------------------------
# 1/7 安装 Nix
#     multi ：Determinate Systems 安装器（默认开启 flakes）
#     single：官方安装器 --no-daemon；/nix 是硬编码前缀，一次性 root 创建/属主修正
#             统一走 run_as_root（sudo → 交互 su → 都不行才给出手动命令退出）
# ---------------------------------------------------------------------------
log "1/7 安装 Nix（${NIX_INSTALL_MODE}-user）"
if have nix; then
  echo "    nix 已安装，跳过"
else
  if [ "$NIX_INSTALL_MODE" = "single" ]; then
    if [ -d /nix ] && [ ! -w /nix ]; then
      echo "    /nix 已存在但当前用户不可写，尝试以 root 修正属主（sudo，无则 su 输 root 密码）…"
      if ! run_as_root chown "$(id -un)" /nix || [ ! -w /nix ]; then
        echo "错误：/nix 属主修正失败。请以 root 执行 chown $(id -un) /nix（WSL 可从 Windows 侧 wsl -d <发行版> -u root 进入）后重试。" >&2
        exit 1
      fi
    fi
    if [ ! -d /nix ]; then
      # 一次性 root 步骤统一走提权前端：sudo 可用与否不再改变流程（原先交给官方
      # 安装器内部 sudo），无 sudo 机器经交互 su 完成，不再要求管理员介入
      if run_as_root sh -c "mkdir -m 0755 /nix && chown $(id -un) /nix" && [ -w /nix ]; then
        echo "    已创建 /nix 并属当前用户（一次性 root 步骤，此后全程无需 root）"
      else
        cat >&2 <<EOF
错误：无法创建 /nix（Nix store 前缀硬编码为 /nix；无 sudo，且 su 不可用 / 非交互终端 / 密码验证未通过）。
请以 root 执行（WSL 可从 Windows 侧 wsl -d <发行版> -u root 进入）：
    mkdir -m 0755 /nix && chown $(id -un) /nix
之后重新运行本脚本（此后全程无需 root）。若本机有 sudo，可去掉 NIX_INSTALL_MODE=single 走多用户安装。
EOF
        exit 1
      fi
    fi
    # 安装器及其内部 nix-env 经 NIX_CONFIG 走 meta.json 镜像（解析在预检阶段），
    # connect-timeout 封顶慢路；步骤 2 会按模式重设同源配置
    export NIX_CONFIG="substituters = $TRUSTED_SUBSTITUTERS
extra-trusted-public-keys = $CACHIX_PUBLIC_KEY
connect-timeout = 5"
    curl -fsSL https://nixos.org/nix/install | sh -s -- --no-daemon
    # 单用户安装后加载 nix 环境
    # shellcheck disable=SC1091  # 运行时才存在的已知 nix profile 路径，静态检查无法跟随
    [ -f "$HOME/.nix-profile/etc/profile.d/nix.sh" ] && . "$HOME/.nix-profile/etc/profile.d/nix.sh"
  else
    curl -fsSL https://install.determinate.systems/nix | sh -s -- install
    # 加载 nix 环境变量（多用户优先，单用户兜底）
    for f in \
      /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh \
      "$HOME/.nix-profile/etc/profile.d/nix.sh"; do
      # shellcheck disable=SC1090  # 动态加载已知 nix profile 路径
      [ -f "$f" ] && . "$f" && break
    done
  fi
fi
have nix || { echo "错误：nix 仍不可用。请打开新 shell 让 nix 进 PATH 后重试。" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 2/7 配置国内镜像 + 社区缓存（cachix）
#     multi ：写 /etc/nix/nix.custom.conf 的 trusted-substituters / extra-trusted-public-keys
#             并让 nix.conf include（daemon 侧授权，用户级 substituters 才会被多用户 daemon 接受）
#     single：无 daemon，用户级 nix.conf 的 substituters + 公钥直接生效，无需任何授权
#     幂等：两种模式均已配置时跳过；用户 nix.conf 已是 HM 托管 symlink 时不追加（nix-cn.nix 接管同一列表）
# ---------------------------------------------------------------------------
log "2/7 配置国内镜像（${NIX_INSTALL_MODE}-user）"
# 列表/公钥单源：repo 根 meta.json（home/nix-cn.nix 也读取该文件，
# 解析在预检阶段——步骤 1 的安装器已先行经 NIX_CONFIG 用过同一份）
if [ "$NIX_INSTALL_MODE" = "multi" ]; then
  NIX_CUSTOM_CONF="/etc/nix/nix.custom.conf"
  NIX_SYSTEM_CONF="/etc/nix/nix.conf"
  if [ -f "$NIX_CUSTOM_CONF" ] && sudo grep -q "nix-community.cachix.org" "$NIX_CUSTOM_CONF"; then
    echo "    已配置国内镜像与社区缓存信任，跳过"
  else
    sudo mkdir -p /etc/nix
    if [ -f "$NIX_CUSTOM_CONF" ] && sudo grep -q '^trusted-substituters' "$NIX_CUSTOM_CONF"; then
      sudo sed -i "s|^trusted-substituters = .*|trusted-substituters = $TRUSTED_SUBSTITUTERS|" "$NIX_CUSTOM_CONF"
    else
      printf 'trusted-substituters = %s\n' "$TRUSTED_SUBSTITUTERS" | sudo tee -a "$NIX_CUSTOM_CONF" > /dev/null
    fi
    # extra- 前缀 = 追加，保证内置的 cache.nixos.org-1 与安装器写入的其他 key 不被顶掉
    if ! sudo grep -q "nix-community.cachix.org-1" "$NIX_CUSTOM_CONF"; then
      printf 'extra-trusted-public-keys = %s\n' "$CACHIX_PUBLIC_KEY" | sudo tee -a "$NIX_CUSTOM_CONF" > /dev/null
    fi
    echo "    已写入 $NIX_CUSTOM_CONF"
  fi
  if [ ! -f "$NIX_SYSTEM_CONF" ] || ! sudo grep -Eq '^!include[[:space:]]+(nix\.custom\.conf|/etc/nix/nix\.custom\.conf)$' "$NIX_SYSTEM_CONF"; then
    printf '\n!include nix.custom.conf\n' | sudo tee -a "$NIX_SYSTEM_CONF" > /dev/null
    echo "    已让 $NIX_SYSTEM_CONF 加载 nix.custom.conf"
  fi
else
  mkdir -p "$(dirname "$NIX_CONF")"
  if [ -L "$NIX_CONF" ]; then
    echo "    $NIX_CONF 已是 Home Manager 托管 symlink，跳过（nix-cn.nix 管理同一镜像列表）"
  else
    if [ -f "$NIX_CONF" ] && grep -q '^substituters' "$NIX_CONF"; then
      echo "    用户级 substituters 已配置，跳过"
    else
      echo "substituters = $TRUSTED_SUBSTITUTERS" >> "$NIX_CONF"
      echo "    已写入用户级 substituters（$NIX_CONF）"
    fi
    # 单用户无 daemon，公钥写在用户级 nix.conf 里直接生效（不会触发受限设置警告）
    if ! grep -q "nix-community.cachix.org-1" "$NIX_CONF" 2>/dev/null; then
      echo "extra-trusted-public-keys = $CACHIX_PUBLIC_KEY" >> "$NIX_CONF"
      echo "    已写入社区缓存公钥（$NIX_CONF）"
    fi
  fi
  # 后续安装和构建使用同一组镜像。
  export NIX_CONFIG="substituters = $TRUSTED_SUBSTITUTERS
extra-trusted-public-keys = $CACHIX_PUBLIC_KEY
connect-timeout = 5"
fi

# ---------------------------------------------------------------------------
# 3/7 配置 GitHub token（可选）
#     token 只写入仓库外的 0600 文件，nix.conf 仅 include 该文件。
#     用户 nix.conf 若已是 HM 托管 symlink 则跳过追加（home/default.nix 的 nix.extraOptions 携带该 include）。
# ---------------------------------------------------------------------------
log "3/7 配置 GitHub token（缓解 API 限流）"
mkdir -p "$(dirname "$NIX_CONF")"
if [ -t 0 ]; then
  read -r -s -p "    粘贴新 GitHub token（回车确认，留空沿用旧值）: " GITHUB_TOKEN
  echo
  if [ -n "$GITHUB_TOKEN" ]; then
    if [[ "$GITHUB_TOKEN" =~ [[:space:]] ]]; then
      echo "错误：GitHub token 不应包含空白字符。" >&2
      exit 1
    fi
    install -m 600 /dev/null "$GITHUB_TOKEN_CONF"
    printf 'access-tokens = github.com=%s\n' "$GITHUB_TOKEN" > "$GITHUB_TOKEN_CONF"
    unset GITHUB_TOKEN
    echo "    已安全写入 $GITHUB_TOKEN_CONF（权限 0600）"
  elif [ -s "$GITHUB_TOKEN_CONF" ]; then
    echo "    未输入新 token，继续沿用旧值"
  else
    echo "    未输入 token，当前保持未配置"
  fi
else
  echo "    当前非交互终端，保留现有 token 配置"
fi

TOKEN_INCLUDE="!include $GITHUB_TOKEN_CONF"
if [ -L "$NIX_CONF" ]; then
  echo "    $NIX_CONF 已是 Home Manager 托管 symlink，跳过追加 token include"
elif ! grep -Fqx "$TOKEN_INCLUDE" "$NIX_CONF" 2>/dev/null; then
  printf '%s\n' "$TOKEN_INCLUDE" >> "$NIX_CONF"
fi

# ---------------------------------------------------------------------------
# 4/7 永久开启 flakes（写入用户 nix.conf，以后直接敲 nix 命令无需额外 flag）
#     同样尊重 HM 托管 symlink（nix-cn.nix 已含 experimental-features）。
# ---------------------------------------------------------------------------
log "4/7 永久开启 flakes"
mkdir -p "$(dirname "$NIX_CONF")"
if [ -L "$NIX_CONF" ]; then
  echo "    $NIX_CONF 已是 Home Manager 托管 symlink，跳过（nix-cn.nix 已开启 flakes）"
elif [ -f "$NIX_CONF" ] && grep -q '^experimental-features' "$NIX_CONF"; then
  echo "    已开启：$(grep '^experimental-features' "$NIX_CONF")"
else
  echo "experimental-features = nix-command flakes" >> "$NIX_CONF"
  echo "    已写入 experimental-features = nix-command flakes"
fi

# 先取得 CLI 和完整的激活产物。保留 HM switch 的世代注册和冲突检查。
log "5/7 准备 Home Manager"
export PATH="$HOME/.nix-profile/bin:$PATH"
home_ref="path:./.#homeConfigurations.${FLAKE_TARGET}"
if ! have home-manager; then
  nix profile add --no-update-lock-file "$home_ref.config.programs.home-manager.package" || {
    rc=$?
    echo "Home Manager 安装失败，尚未备份用户文件。日志 $LOG_FILE" >&2
    exit "$rc"
  }
fi
have home-manager || { echo "错误：home-manager 安装失败。" >&2; exit 1; }

log "6/7 构建 $FLAKE_TARGET（尚未移动用户文件）"
nix build --no-link --no-update-lock-file "$home_ref.activationPackage" || {
  rc=$?
  echo "构建失败，尚未备份用户文件。日志 $LOG_FILE" >&2
  exit "$rc"
}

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
  echo "安装未完成，请检查 $LOG_FILE 及 Home Manager 世代。" >&2
  exit "$rc"
}

log "7/7 备份并激活 $FLAKE_TARGET"
moved=()
trap restore_dotfiles EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
for f in "${DOTFILES[@]}"; do
  [ -f "$f" ] && [ ! -L "$f" ] || continue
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
home-manager switch -b backup --flake "path:./.#${FLAKE_TARGET}"
trap - EXIT HUP INT TERM

# 激活后自检（fail-loud）：HM 接管 bash 登录链后，单用户安装在用户 dotfile 里写下的
# PATH 钩子会随之失效 —— default.nix 的 home.sessionPath 负责补上；此处用
# 干净环境起一个 bash 登录 shell 验证 nix 仍可用，防止同类回归静默通过。
# （zsh/fish 走 rc 追加段、仅交互会话生效，非交互登录链测不了，不在本检查范围。）
if ! env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" TERM="${TERM:-xterm}" \
     /bin/bash -lc 'command -v nix >/dev/null 2>&1'; then
  echo "错误：激活后新 bash 登录 shell 的 PATH 中找不到 nix。" >&2
  echo "      检查 home/default.nix 的 home.sessionPath 是否包含 ~/.nix-profile/bin。" >&2
  exit 1
fi
echo "    自检通过：干净 bash 登录 shell 中 nix 可用（PATH 钩子在 HM 接管 dotfile 后仍有效）"

cat <<EOF

完成。请打开新 shell（或 exec bash -l）以加载新环境。

  · 首次激活已完成，无需再次 switch。
  · 核对日志中的 .bak-$TS 及 Home Manager 创建的 .backup 文件，按需合并原 SSH 主机配置。
  · 使用 zsh 或 fish 时请重开交互终端。fish 无 bass 时仅加入 profile 路径。
  · 日常维护：cd "$REPO_ROOT" 后使用 roam status、roam module list 和 roam switch。
EOF
