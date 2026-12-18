#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
# shellcheck disable=SC2034,SC2154  # kernel is initialized by core.sh
# --- gc：手动清理旧世代与无引用 store 路径 ---
gc_usage() {
  cat <<'EOF'
用法：roam gc [选项]

  --older-than Nd  清理超过 N 天的旧世代，默认 14d（N 必须为正整数）
  --all            清理全部非当前世代
  --system         在用户清理之后，也以 root 清理系统/root 的旧世代
  --dry-run        仅打印将运行的命令，不删除世代、不执行垃圾回收
  -h, --help       显示本帮助

请以普通用户运行，gc 在需要时自行调用 sudo。
删除的世代将无法直接回滚；仍被当前环境或其他 GC 根引用的包会保留。
EOF
}

cmd_gc() {
  local period=14d policy=age policy_set=false system_gc=false dry_run=false
  local os_name environment gc_bin
  local gc_args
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

  if [ "${SUDO_USER:-root}" != root ] && [ "$EUID" -eq 0 ]; then
    die 'gc: 请去掉外层 sudo，以便先清理你自己的 Home Manager 世代；需要时 gc 会调用 sudo'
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
  if [ "$system_gc" = true ] && [ "$EUID" -ne 0 ]; then
    command -v sudo >/dev/null 2>&1 || die 'gc: 系统清理需要 sudo'
  fi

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
  gc_run "$gc_bin" "${gc_args[@]}"
  if [ "$system_gc" = true ] && [ "$EUID" -ne 0 ]; then
    gc_run sudo -H -- "$gc_bin" "${gc_args[@]}"
  fi
}
