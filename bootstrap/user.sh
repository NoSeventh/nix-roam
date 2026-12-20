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

# 提权与建号只使用宿主路径，避开项目工具、个人 profile 和导出的命令函数。
bootstrap_host_path() { printf '%s' '/usr/sbin:/usr/bin:/sbin:/bin'; }

host_has() {
  local PATH
  PATH="$(bootstrap_host_path)"
  type -P -- "$1" >/dev/null
}

host_sudo() {
  local PATH tool
  PATH="$(bootstrap_host_path)"
  if [ "$1" = -v ]; then command sudo -v; return; fi
  tool="$(type -P -- "$1")" || return 1
  shift
  command sudo -- "$tool" "$@"
}

run_as_root() {
  if host_has sudo; then
    host_sudo "$@"
  elif host_has su && [ -t 0 ]; then
    su_root "$@"
  else
    return 1
  fi
}

su_root() {
  local PATH cmd tool
  PATH="$(bootstrap_host_path)"
  tool="$(type -P -- "$1")" || return 1
  shift
  printf -v cmd '%q ' "$tool" "$@"
  command su -c "PATH=$PATH; export PATH; $cmd"
}

# 建号只能在目标用户及家目录均不存在时执行。预检也走同一守卫。
validate_user_request() {
  local PATH
  PATH="$(bootstrap_host_path)"
  if [ "$FLAKE_USER" = root ] || [[ "$FLAKE_USER" = -* ]] ||
     { [ "$CREATE_USER" = true ] && ! [[ "$FLAKE_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_.-]*$ ]]; }; then
    echo '错误：请在 meta.json 中指定普通 Linux 用户。' >&2
    return 1
  fi
  if [ "$CREATE_USER" = false ]; then
    if [ "$CURRENT_USER" != "$FLAKE_USER" ]; then
      echo "错误：登录用户 $CURRENT_USER 与目标 $FLAKE_USER 不符。请切换账号或修改 meta.json。建号需显式指定 --create-user。" >&2
      return 1
    fi
    return 0
  fi
  if command id "$FLAKE_USER" >/dev/null 2>&1; then
    echo "错误：系统已存在用户 $FLAKE_USER，请以该用户登录，不要传 --create-user。" >&2
    return 1
  fi
  if [ -e "$EXPECTED_HOME" ] || [ -L "$EXPECTED_HOME" ]; then
    echo "错误：建号不会接管已有路径 $EXPECTED_HOME。" >&2
    return 1
  fi
  if [ "$EUID" -ne 0 ] && ! host_has sudo; then
    echo '错误：建号需要 root 或系统 sudo。' >&2
    return 1
  fi
}

# 以下操作只由 prepare_user 在交互确认后调用。
account_admin() {
  if [ "$EUID" -eq 0 ]; then command "$@"; else host_sudo "$@"; fi
}

# Check both the destination and its containing directory before a privileged
# append or replacement. Never read special files to decide whether to write.
admin_config_safe() {
  local PATH path mode
  PATH="$(bootstrap_host_path)"
  for path in "${1%/*}" "$1"; do
    [ ! -L "$path" ] || return 1
    [ -e "$path" ] || continue
    if [ "$path" = "$1" ]; then
      [ -f "$path" ] && [ "$(command stat -c %h "$path")" = 1 ] || return 1
    else
      [ -d "$path" ] || return 1
    fi
    [ "$(command stat -c %u "$path")" = 0 ] || return 1
    mode="$(command stat -c %a "$path")" || return 1
    (( (8#$mode & 0022) == 0 )) || return 1
  done
}

configure_wsl_user() {
  local conf=/etc/wsl.conf input=/dev/null merged backup
  backup="$conf.bak-$TS"
  if ! admin_config_safe "$conf" || [ -e "$backup" ] || [ -L "$backup" ]; then
    echo '错误：WSL 配置为链接或备份已存在，未修改。' >&2
    return 1
  fi
  if [ -e "$conf" ]; then
    [ -f "$conf" ] && [ -r "$conf" ] || return 1
    input="$conf"
  fi
  merged="$(wsl_conf_merge "$FLAKE_USER" "$input")" || return 1
  if [ "$input" = "$conf" ]; then account_admin cp -a "$conf" "$backup" || return 1; fi
  printf '%s\n' "$merged" | account_admin tee "$conf" >/dev/null || return 1
  echo "    已设置 WSL 默认用户 $FLAKE_USER。Windows 侧 wsl --shutdown 后重开生效。"
}

prepare_user() {
  local mode="$1" PATH login_bash answer destination rerun cmd group
  PATH="$(bootstrap_host_path)"
  if [ ! -t 0 ]; then echo '错误：--create-user 需要交互终端。' >&2; exit 1; fi
  login_bash=/bin/bash
  if [ ! -x "$login_bash" ]; then login_bash="$(type -P bash)" || exit 1; fi
  echo "计划创建 $FLAKE_USER，家目录 $EXPECTED_HOME，管理组=$GRANT_ADMIN，WSL 默认账号=$WSL_DEFAULT。"
  read -r -p '确认建号、设置密码并继续安装？[y/N] ' answer
  case "$answer" in y|Y) ;; *) echo '已取消建号。' >&2; exit 1 ;; esac
  account_admin useradd -m -d "$EXPECTED_HOME" -s "$login_bash" "$FLAKE_USER"
  if [ "$GRANT_ADMIN" = true ]; then
    for group in sudo wheel; do
      account_admin usermod -aG "$group" "$FLAKE_USER" 2>/dev/null || true
    done
    command id -nG "$FLAKE_USER" | tr ' ' '\n' | grep -qx -e sudo -e wheel \
      || echo '警告：未加入 sudo 或 wheel，请管理员核对。' >&2
  fi
  account_admin passwd "$FLAKE_USER"
  if [ "$WSL_DEFAULT" = true ]; then
    configure_wsl_user || echo '警告：WSL 配置未成功更新，请检查配置和备份。' >&2
  fi
  # 新用户可能没有提权能力。只为全新单用户安装创建目录。
  if ! have nix && [ ! -e /nix ] && [ ! -L /nix ] &&
     { [ "$mode" = single ] || { [ "$mode" = auto ] && [ "$GRANT_ADMIN" = false ]; }; }; then
    account_admin mkdir -m 0755 /nix
    account_admin chown "$FLAKE_USER" /nix
  fi

  # 始终以新用户身份写入检出。root 的原检出可能在 /root 下。
  destination="$EXPECTED_HOME/nix-roam"
  rerun="$REPO_ROOT/bootstrap/linux.sh"
  if [ "$EUID" -eq 0 ]; then
    local switcher=su
    if ! host_has su; then switcher=runuser; fi
    printf -v cmd 'mkdir %q && tar -xf - -C %q' "$destination" "$destination"
    if tar -cf - -C "$REPO_ROOT" . | "$switcher" "$FLAKE_USER" -c "$cmd"; then
      rerun="$destination/bootstrap/linux.sh"
    fi
  elif command sudo -u "$FLAKE_USER" -- "$(type -P cp)" -a "$REPO_ROOT" "$destination"; then
    rerun="$destination/bootstrap/linux.sh"
  fi
  if [ "$rerun" = "$REPO_ROOT/bootstrap/linux.sh" ]; then
    echo '警告：复制失败，尝试复用原检出。' >&2
  fi

  # 不把建号、加组或 WSL 请求带入新用户会话。
  set -- "$FLAKE_TARGET"
  if [ "$CONFIGURE_DAEMON" = true ]; then set -- --configure-daemon "$@"; fi
  log "以 $FLAKE_USER 继续安装"
  if [ "$EUID" -eq 0 ]; then
    printf -v cmd '%q ' "$login_bash" "$rerun" "$@"
    exec "$switcher" --login "$FLAKE_USER" -c "$cmd"
  else
    exec sudo --login --user "$FLAKE_USER" -- "$login_bash" "$rerun" "$@"
  fi
}
