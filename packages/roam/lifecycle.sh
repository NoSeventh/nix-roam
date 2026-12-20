#!/usr/bin/env bash
# Shared by bootstrap and roam. The capture phase must work before jq, Git,
# GNU mv, or a Nix profile is available. Never source a saved manifest.
# shellcheck disable=SC2034
life_error() { printf 'nix-roam: %s\n' "$*" >&2; exit 1; }

life_present() { [ -L "$1" ] || [ -e "$1" ]; }

life_path() {
  local rest="${1#/}" node='' part
  [[ "$1" = /* && "$1" != *$'\n'* && "$1" != *$'\t'* ]] || life_error '需要绝对路径'
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    case "$part" in ''|.|..) life_error "路径不安全：$1" ;; esac
    node="$node/$part"
    [ ! -L "$node" ] || life_error "拒绝经过符号链接：$node"
    if [[ "$rest" != */* ]]; then break; fi
    rest="${rest#*/}"
  done
}

life_init() {
  case "$1" in
    x86_64-linux|aarch64-linux) life_host="$1" ;;
    *) life_error '无法识别备份目标架构' ;;
  esac
  life_home_paths=(.bashrc .bash_profile .bash_login .profile .zprofile .zshrc .config/fish/config.fish
    .gitconfig .config/git/config .ssh/config .config/nix/nix.conf)
  life_root="${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam"
  life_tx="$life_root/transactions"
  life_install="$life_root/installation.json"
  life_pending="$life_tx/restore.pending"
  life_removal="$life_tx/uninstall.pending"
  life_removed="$life_tx/uninstalled"
  life_path "$life_root"
  case "$life_root/" in
    /nix/store/*) life_error '拒绝写入 Nix store' ;;
    "$(pwd -P)"/*) [ "${2:-}" = read ] || life_error '备份目录必须位于仓库之外' ;;
  esac
  if life_present "$life_root"; then
    [ -d "$life_root" ] && [ -O "$life_root" ] || life_error '状态目录归属异常'
    local mode
    mode="$(stat -c %a "$life_root")"
    (( (8#$mode & 0022) == 0 )) || life_error '状态目录不能允许组或其他用户写入'
  fi
  local dir
  for dir in "$life_tx" "$life_root/baseline" "$life_root/snapshots"; do
    if life_present "$dir"; then life_private "$dir" 700; fi
  done
  if life_present "$life_install"; then life_private "$life_install" 600; fi
}

life_private() {
  local p="$1" mode="$2"
  if [ ! -L "$p" ] && [ -O "$p" ] && [ "$(stat -c %a "$p")" = "$mode" ]; then
    if [ "$mode" = 700 ] && [ -d "$p" ]; then return; fi
    if [ "$mode" = 600 ] && [ -f "$p" ] && [ "$(stat -c %h "$p")" = 1 ]; then return; fi
  fi
  life_error "备份类型、属主或权限异常：$p"
}

life_lock() {
  (umask 077; mkdir -p "$life_tx")
  life_private "$life_tx" 700
  (umask 077; mkdir "$life_tx/writer.lock" 2>/dev/null) ||
    life_error "备份写入锁已存在。请确认无其他写入进程后核对 $life_tx/writer.lock"
  trap life_unlock EXIT
  if [ "${1:-}" != uninstall ] && life_present "$life_removal"; then
    life_error '有未完成的卸载。请回到仓库运行 bash packages/roam.sh uninstall --resume --dry-run'
  fi
  if [ "${1:-}" != recovery ] && life_present "$life_pending"; then
    life_error '有未完成的恢复。请先运行 roam restore --resume --dry-run 或 roam restore --cancel'
  fi
}

life_unlock() { rmdir "$life_tx/writer.lock"; }

life_sha() {
  local digest
  digest="$(sha256sum < "$1")" || life_error '计算校验和失败'
  printf '%s' "${digest%% *}"
}

life_generation() {
  local link="${XDG_STATE_HOME:-$HOME/.local/state}/home-manager/gcroots/current-home"
  if [ -L "$link" ]; then
    readlink -f "$link" || life_error '无法解析当前激活记录'
  fi
}

life_fixed() {
  local f
  for f in "${life_home_paths[@]}"; do
    life_capture home "$f" "$HOME/$f"
  done
  life_capture repo flake.lock "$PWD/flake.lock"
  life_capture repo "local.$life_host.json" "$PWD/local.$life_host.json"
}

life_loader() {
  local src="$1"
  if [ ! -L "$src" ] && [ -f "$src" ]; then
    if grep -qFx '# >>> nix-roam session >>>' "$src" && grep -qFx '# <<< nix-roam session <<<' "$src"; then
      echo marked
      return
    elif grep -qF 'appended by nix-roam; safe to remove' "$src"; then
      echo legacy
      return
    fi
  fi
  echo -
}

life_sensitive() {
  local rc=0
  grep -Eq '^[[:space:]]*((extra-)?access-tokens|(export[[:space:]]+)?(GH_TOKEN|GITHUB_TOKEN))[[:space:]]*=|^-----BEGIN .*PRIVATE KEY-----' "$1" || rc=$?
  [ "$rc" -le 1 ] || life_error '无法检查文件中的敏感字段'
  [ "$rc" = 0 ]
}

# Keys and blob numbers are separate. A path from disk is never used as a
# destination. Scope and name are informational, not shell instructions.
life_capture() {
  local scope="$1" name="$2" src="$3" kind mode=- digest=- loader=-
  local blob="$life_stage/files/$life_count"
  life_path "${src%/*}"
  if [ -L "$src" ]; then kind='link'
  elif [ ! -e "$src" ]; then kind=absent
  elif [ -d "$src" ]; then kind=directory
  elif [ -f "$src" ]; then
    kind='file'
    if life_sensitive "$src"; then
      kind=excluded
      if [ "$life_preview" = false ]; then echo "发现敏感字段，未复制 $name 的内容" >&2; fi
    fi
    case "$name" in
      .zshrc|.config/fish/config.fish) loader="$(life_loader "$src")" ;;
    esac
  else life_error "跳过备份前请处理特殊文件：$name"
  fi
  if [ "$kind" != absent ]; then mode="$(stat -c %a "$src")"; fi
  if [ "$life_preview" = true ]; then
    printf '  %-10s %s  %s %s\n' "$scope" "$name" "$kind" "$loader"
    return
  fi
  case "$kind" in
    file) cat "$src" > "$blob"; digest="$(life_sha "$blob")" ;;
    link) readlink -n "$src" > "$blob"; digest="$(life_sha "$blob")" ;;
  esac
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$scope" "$name" "$kind" "$mode" "$digest" "$loader" >> "$life_stage/index"
  life_count=$((life_count + 1))
}

life_start() {
  local active commit=- nix=no hm=no
  life_count=0
  active="$(life_generation)"
  if command -v nix >/dev/null 2>&1; then nix=yes; fi
  if command -v home-manager >/dev/null 2>&1; then hm=yes; fi
  if [ -e .git ] && command -v git >/dev/null 2>&1; then
    commit="$(git rev-parse --verify HEAD 2>/dev/null || printf '-')"
  fi
  mkdir "$life_stage/files"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$EUID" "$life_host" "$HOME" \
    "$(date +%Y%m%d-%H%M%S)" "${active:--}" "$nix" "$hm" "$commit" > "$life_stage/index"
  life_fixed
}

life_check_removed() {
  local record="$life_install"
  life_private "$life_removed" 700
  life_private "$life_removed/plan.json" 600
  life_private "$life_removed/plan.sha256" 600
  life_private "$life_removed/installation.sha256" 600
  if ! life_present "$record"; then record="$life_removed/installation.json"; fi
  life_private "$record" 600
  [ "$(life_sha "$life_removed/plan.json")" = "$(cat "$life_removed/plan.sha256")" ] &&
    [ "$(life_sha "$record")" = "$(cat "$life_removed/installation.sha256")" ] ||
    life_error '卸载记录损坏，请先核对上次安装记录'
}

# A failed installer can change shell files even if no activation was built.
# Keep the original capture across retries. Only a complete capture is reused.
life_before_install() (
  umask 077
  local life_stage="$life_tx/initial" life_preview=false active
  # A completed uninstall ends a baseline's lifetime. Retain its originals
  # alongside the receipt when a new bootstrap begins, even without jq.
  if life_present "$life_removed"; then
    life_check_removed
    if [ -n "$(life_generation)" ]; then life_error '卸载后已有其他激活世代，请先核对安装记录'; fi
    local old archive
    for old in "$life_install" "$life_root/baseline"; do
      if life_present "$old"; then
        if life_present "$life_removed/${old##*/}"; then life_error '上次卸载存档冲突'; fi
        mv "$old" "$life_removed/"
      fi
    done
    archive="$(mktemp -d "$life_tx/uninstall-complete.XXXXXXXX")"
    mv "$life_removed" "$archive/record"
    echo "上次安装记录已保存到 $archive/record"
  fi
  if life_present "$life_install" || life_present "$life_root/baseline"; then return 0; fi
  if life_present "$life_stage"; then
    life_check_initial
    return 0
  fi
  active="$(life_generation)"
  if [ -x "$HOME/.nix-profile/bin/roam" ] ||
     { [ -n "$active" ] && [ -x "$active/home-path/bin/roam" ]; }; then
    echo '检测到旧安装，未创建原始基线。请用 bash packages/roam.sh backup --adopt --dry-run 核对。'
    return 0
  fi
  mkdir "$life_stage"
  life_start
  life_sha "$life_stage/index" > "$life_stage/complete"
  echo '已暂存首次引导前的配置，构建成功后生成清单。'
)

life_check_initial() {
  local dir="$life_tx/initial" uid host home rest i=0 digest
  life_private "$dir" 700
  life_private "$dir/files" 700
  life_private "$dir/index" 600
  life_private "$dir/complete" 600
  [ "$(life_sha "$dir/index")" = "$(cat "$dir/complete")" ] || life_error '初始记录不完整'
  IFS=$'\t' read -r uid host home rest < "$dir/index"
  [ "$uid" = "$EUID" ] && [ "$host" = "$life_host" ] && [ "$home" = "$HOME" ] ||
    life_error '初始记录与当前账号、家目录或架构不符'
  {
    read -r _
    while IFS=$'\t' read -r _ _ _ _ digest _; do
      if [ "$digest" != - ]; then
        life_private "$dir/files/$i" 600
        [ "$(life_sha "$dir/files/$i")" = "$digest" ] || life_error "初始文件 $i 校验失败"
      fi
      i=$((i + 1))
    done
  } < "$dir/index"
}
