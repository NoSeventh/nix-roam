#!/usr/bin/env bash
# 仅定义函数。linux.sh 完成预检后才允许交互、提权和切换账号。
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
# su -c 只收一个命令串，使用 %q 分别转义参数后拼接。
# %q 对普通词只产生空格/& 等反斜杠转义（POSIX sh 兼容）；本路径不传控制字符，
# 不会触发 $'…' 形式。
su_root() {  # $@ = 同上
  local cmd
  printf -v cmd '%q ' "$@"
  su -c "$cmd"
}

configure_wsl_user() {
  local SUDO="$1" WSL_CONF WSL_ANSWER WSL_TMP WSL_IN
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
}

prepare_user() {
  local platform="$1"
  shift
  local login_bash IS_ROOT PRIV_OK GUARD_ANSWER SUDO NEW_HOME NEW_REPO RERUN RERUN_CMD
  if [ "$CURRENT_USER" = "$FLAKE_USER" ]; then return 0; fi
  if id "$FLAKE_USER" >/dev/null 2>&1; then
    echo "错误：当前用户 ${CURRENT_USER} 与 meta.json 定义的 username ${FLAKE_USER} 不一致，且系统已存在用户 ${FLAKE_USER}（不改动既有账号）。" >&2
    echo "      请以 ${FLAKE_USER} 登录后重跑本脚本（root 可直接 su -l ${FLAKE_USER}；WSL 可从 Windows 侧 wsl -u ${FLAKE_USER} 进入），" >&2
    echo "      或编辑 meta.json 的 username 为 \"${CURRENT_USER}\"（单点定义）后重跑。" >&2
    exit 1
  fi
  IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
  PRIV_OK=0
  if [ "$IS_ROOT" -eq 1 ] || { have sudo && sudo -v 2>/dev/null; }; then PRIV_OK=1; fi
  if [ ! -t 0 ] || [ "$PRIV_OK" -ne 1 ]; then
    echo "错误：当前用户 ${CURRENT_USER} 与 meta.json 定义的 username ${FLAKE_USER} 不一致（非交互终端，或既非 root 又无可用 sudo，无法询问建号）。" >&2
    echo "      如需以 ${CURRENT_USER} 使用本仓库：编辑 meta.json 的 username 为 \"${CURRENT_USER}\"（单点定义），" >&2
    echo "      然后重新运行本脚本（target 按架构自动选择，无需传参）；" >&2
    echo "      或由管理员创建用户 ${FLAKE_USER}（useradd -m）并以其登录重跑。" >&2
    exit 1
  fi
  read -r -p "当前用户 ${CURRENT_USER} 与 meta.json 定义的 username ${FLAKE_USER} 不一致。创建系统用户 ${FLAKE_USER} 并以它继续安装？[y/N] " GUARD_ANSWER
  case "$GUARD_ANSWER" in
    y|Y) ;;
    *)
      echo "错误：已选择不创建用户。如需以 ${CURRENT_USER} 使用本仓库：" >&2
      echo "      编辑 meta.json 的 username 为 \"${CURRENT_USER}\"（单点定义），然后重新运行本脚本（target 按架构自动选择，无需传参）。" >&2
      exit 1
      ;;
  esac

  # root 直跑不加 sudo 前缀；非 root 借当前会话的 sudo 提权
  if [ "$IS_ROOT" -eq 1 ]; then SUDO=""; else SUDO="sudo"; fi
  echo "    创建用户 ${FLAKE_USER}（useradd -m，shell 用 bash）"
  login_bash=/bin/bash
  if [ ! -x "$login_bash" ]; then login_bash="$(type -P bash)"; fi
  $SUDO useradd -m -d "$EXPECTED_HOME" -s "$login_bash" "$FLAKE_USER" || { echo "错误：useradd ${FLAKE_USER} 失败。" >&2; exit 1; }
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
  NEW_HOME="$EXPECTED_HOME"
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
  if [ "$platform" = WSL2 ]; then
    configure_wsl_user "$SUDO"
  fi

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
}
