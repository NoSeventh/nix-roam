#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
mnt_usage() {
  cat <<'EOF'
用法：roam mnt [动作]（无需仓库检出目录）

  start               启动 SSHFS 并检查挂载结果
  stop                卸载 SSHFS
  status              查看挂载状态（默认）
  -h, --help          显示本帮助

profile 提供 SSHFS 和挂载查询工具。宿主提供 FUSE 设备及 fusermount3 或 fusermount。
EOF
}

mnt_mount_point="${ROAM_MNT_MOUNT_POINT:-$HOME/mnt/juno}"
mnt_remote="${ROAM_MNT_REMOTE:-xuqihao@lxlogin.ihep.ac.cn:/}"
mnt_state_dir="${ROAM_MNT_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam}"

mnt_require() {
  command -v "$1" >/dev/null 2>&1 && return 0
  case "$1" in
    fusermount) die "mnt 卸载需要宿主的 fusermount3 或 fusermount" ;;
    *) die "mnt 需要 $1，请检查 PATH 并执行 roam switch 更新用户环境" ;;
  esac
}

mnt_is_mounted() {
  # 不解析挂载点，避免触发 autofs。
  findmnt -rn --nocanonicalize --mountpoint "$mnt_mount_point" --types fuse.sshfs >/dev/null
}

mnt_start() {
  local lock_file log_file pid attempt rc
  mnt_require findmnt
  mnt_require sshfs
  life_path "$mnt_mount_point"
  # shellcheck disable=SC2174  # Only the new mount point needs 0755.
  (umask 077; mkdir -p -m 0755 "$mnt_mount_point") || return
  life_state_dir "$mnt_state_dir"

  mnt_require flock
  mnt_require nohup
  lock_file="$mnt_state_dir/mnt.lock"
  log_file="$mnt_state_dir/mnt.log"
  (
    life_mnt_file "$lock_file"
    exec 9>>"$lock_file" || exit
    flock -w 20 9 || die '等待 mnt 启动锁超时'
    mnt_is_mounted && exit 0
    life_mnt_file "$log_file"
    nohup sshfs -f "$mnt_remote" "$mnt_mount_point" \
      -o reconnect,ServerAliveInterval=15,ServerAliveCountMax=3,idmap=user,BatchMode=yes,StrictHostKeyChecking=yes,ConnectTimeout=10 \
      >>"$log_file" 2>&1 </dev/null 9>&- &
    pid=$!
    for ((attempt = 0; attempt < 15; attempt++)); do
      if mnt_is_mounted; then exit 0; fi
      if ! kill -0 "$pid" 2>/dev/null; then
        wait "$pid"
        rc=$?
        printf 'roam: SSHFS 未建立挂载，请检查 %s\n' "$log_file" >&2
        [ "$rc" -ne 0 ] || rc=1
        exit "$rc"
      fi
      sleep 1
    done
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    die "SSHFS 挂载超时，请检查 $log_file"
  )
}

mnt_stop() {
  mnt_require findmnt
  mnt_is_mounted || return 0
  if command -v fusermount3 >/dev/null 2>&1; then
    fusermount3 -u "$mnt_mount_point"
  else
    mnt_require fusermount
    fusermount -u "$mnt_mount_point"
  fi
}

mnt_status() {
  mnt_require findmnt
  if mnt_is_mounted; then
    printf '%s\n' "mounted: $mnt_mount_point"
  else
    printf '%s\n' "not mounted: $mnt_mount_point"
    return 1
  fi
}

cmd_mnt() (
  local action="${1:-status}"
  [ "$#" -le 1 ] \
    || die 'roam mnt 只接受一个动作参数（start / stop / status）'
  case "$action" in
    -h | --help)
      mnt_usage
      return 0
      ;;
    start | stop | status)
      ;;
    *)
      mnt_usage >&2
      die "未知 mnt 动作：$action"
      ;;
  esac

  case "$action" in
    start)
      # Serialize only startup and verification. The SSHFS daemon inherits
      # neither the writer lock nor the startup flock.
      life_init "$(standalone_target)" read
      life_lock
      # An interactive Bash can call start on every launch. Do not open a log
      # for an existing mount. Keep the second check under the startup flock.
      if command -v findmnt >/dev/null && mnt_is_mounted; then return 0; fi
      run_logged mnt-start mnt_start ;;
    stop) run_logged mnt-stop mnt_stop ;;
    status) mnt_status ;;
  esac
)
