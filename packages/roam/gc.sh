#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
# shellcheck disable=SC2034,SC2154  # kernel is initialized by core.sh
# --- gc：手动清理旧世代与无引用 store 路径 ---
gc_usage() {
  cat <<'EOF'
用法：roam gc [选项]

  --older-than Nd  清理超过 N 天的旧世代，默认 14d（N 必须为正整数）
  --all            清理全部非当前世代
  --system         多用户 Nix 专用，校验系统工具后依次清理用户和系统世代
  --dry-run        仅打印将运行的命令，不删除世代、不执行垃圾回收
  -h, --help       显示本帮助

请以普通用户运行，gc 在需要时自行调用 sudo。
删除的世代将无法直接回滚；仍被当前环境或其他 GC 根引用的包会保留。
EOF
}

# Check every path component including symlink targets. A final realpath
# alone would miss a replaceable profile link in a user-owned directory.
gc_trusted_path() {
  local rest="${1#/}" dir='' part node meta mode target hops=0
  [[ "$1" = /* ]] || return 1
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    if [[ "$rest" = */* ]]; then rest="${rest#*/}"; else rest=''; fi
    case "$part" in
      ''|.) continue ;;
      ..) dir="${dir%/*}"; continue ;;
    esac
    node="$dir/$part"
    meta="$(command stat -c '%u:%a' -- "$node" 2>/dev/null)" || return 1
    [[ "$meta" =~ ^0:[0-7]+$ ]] || return 1
    if [ -L "$node" ]; then
      hops=$((hops + 1))
      [ "$hops" -le 40 ] || return 1
      target="$(command readlink -- "$node")" || return 1
      if [[ "$target" = /* ]]; then dir=''; fi
      rest="$target/$rest"
    else
      mode="${meta#*:}"
      # Multi-user Nix may give nixbld write access to a sticky store.
      if (( (8#$mode & 0022) != 0 )); then
        [ "$node" = /nix/store ] && [ "$mode" = 1775 ] || return 1
      fi
      dir="$node"
    fi
  done
}

gc_system_tools() {
  local PATH candidate
  PATH="$(native_path)"
  if [ ! -S /nix/var/nix/daemon-socket/socket ] ||
     ! gc_trusted_path /nix/var/nix/daemon-socket || ! gc_trusted_path /nix/store; then
    die 'gc --system 仅支持由 root 管理且有 daemon 的多用户 Nix。单用户请运行 roam gc'
  fi
  gc_sudo="$(type -P sudo)" || die "gc: 需要系统 sudo"
  gc_trusted_path "$gc_sudo" || die 'gc: 需要可信的系统 sudo'
  for candidate in /nix/var/nix/profiles/default/bin/nix-collect-garbage \
    /usr/bin/nix-collect-garbage /bin/nix-collect-garbage; do
    if [ -f "$candidate" ] && [ -x "$candidate" ] && gc_trusted_path "$candidate"; then
      # Keep the original basename for Nix's multicall executable.
      gc_admin="$candidate"
      return 0
    fi
  done
  die 'gc: 未找到由 root 管理的系统 nix-collect-garbage，未执行清理'
}

cmd_gc() {
  local period=14d policy=age policy_set=false system_gc=false dry_run=false
  local os_name environment gc_bin
  local gc_args gc_admin gc_sudo
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --older-than)
        [ "$#" -ge 2 ] || die 'gc: --older-than 需要参数，例如 30d'
        [ "$policy_set" = false ] || die 'gc: --older-than 与 --all 只能指定一次且不能混用'
        [[ "$2" =~ ^[1-9][0-9]*d$ ]] || die 'gc: 保留期限必须是正整数天，例如 14d'
        period="$2"
        policy_set=true
        shift 2
        ;;
      --all)
        [ "$policy_set" = false ] || die 'gc: --older-than 与 --all 只能指定一次且不能混用'
        policy=all
        policy_set=true
        shift
        ;;
      --system) system_gc=true; shift ;;
      --dry-run) dry_run=true; shift ;;
      -h | --help) gc_usage; return 0 ;;
      *) gc_usage >&2; die "gc: 未知参数：$1" ;;
    esac
  done

  [ "$kernel" = Linux ] || die "gc: 不支持的系统：$kernel"
  os_name="$(os_pretty_name)"
  environment="${os_name:-Linux}（独立 Nix）"
  if is_wsl; then environment="${os_name:-Linux} / WSL（独立 Nix）"; fi
  printf '当前环境：%s\n' "$environment"

  if [ "$EUID" -eq 0 ]; then
    die 'gc: 请去掉外层 sudo，以便先清理你自己的 Home Manager 世代；需要时 gc 会调用 sudo'
  fi

  if [ "$dry_run" = false ] && life_present "$(state_dir)/transactions/uninstall.pending"; then
    die '卸载尚未完成，请先续做，保留恢复所需的世代'
  fi
  # 不依赖 sudo 的 PATH；也兼容尚未加载 Nix shell 环境的终端。
  gc_bin="$(type -P nix-collect-garbage || true)"
  if [ -z "$gc_bin" ]; then
    for candidate in \
      "$HOME/.nix-profile/bin/nix-collect-garbage" \
      /nix/var/nix/profiles/default/bin/nix-collect-garbage; do
      if [ -x "$candidate" ]; then
        gc_bin="$candidate"
        break
      fi
    done
  fi
  [ -n "$gc_bin" ] || die 'gc: 未找到 nix-collect-garbage，请先安装 Nix 或加载 Nix 环境'
  if [ "$system_gc" = true ]; then gc_system_tools; fi

  # 先用户、后系统；预览模式不调用任何清理命令
  gc_args=(--delete-older-than "$period")
  if [ "$policy" = all ]; then
    gc_args=(--delete-old)
  fi
  gc_run() {
    printf '执行：'
    printf ' %q' "$@"
    printf '\n'
    if [ "$dry_run" = false ]; then
      "$@"
    fi
  }

  printf '旧世代删除后无法直接回滚；仍被引用的包会保留。\n'
  if [ "$dry_run" = true ]; then
    printf '预览模式：仅显示命令，不估算可释放空间。\n'
  fi
  gc_run "$gc_bin" "${gc_args[@]}" || return
  if [ "$system_gc" = true ]; then
    PATH="$(native_path)" gc_run "$gc_sudo" -H -- "$gc_admin" "${gc_args[@]}"
  fi
}
