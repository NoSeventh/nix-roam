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

# Shared by early bootstrap and the installed CLI. Existing legacy state
# directories can be readable, but must never be writable by other users.
life_state_dir() {
  local dir="$1" mode
  life_path "$dir"
  if [ "${2:-}" != read ] && ! life_present "$dir"; then
    (umask 077; mkdir -p -- "$dir") || life_error '无法创建状态目录'
  fi
  [ -d "$dir" ] && [ -O "$dir" ] || life_error "状态目录归属异常：$dir"
  mode="$(stat -c %a "$dir")" || life_error '无法检查状态目录'
  (( (8#$mode & 0022) == 0 )) || life_error '状态目录不能允许组或其他用户写入'
}

# Check before opening (including before grep, which would block on a FIFO).
life_plain() {
  local file="$1"
  if [[ "$file" != /* ]]; then file="$PWD/${file#./}"; fi
  life_path "${file%/*}"
  if life_present "$file"; then
    [ ! -L "$file" ] && [ -f "$file" ] && [ -O "$file" ] &&
      [ "$(stat -c %h "$file")" = 1 ] && [ -r "$file" ] && [ -w "$file" ] ||
      life_error "拒绝写入非本人、不可读写、链接或特殊文件：$file"
  fi
}

life_new_log() (
  umask 077
  local file
  case "$1/" in /nix/store/*) life_error '拒绝在 store 中记录日志' ;; esac
  if [ -f flake.nix ] && [ -f meta.json ] && [[ "$1/" = "$(pwd -P)"/* ]]; then
    life_error '日志目录必须位于仓库之外'
  fi
  life_state_dir "$1"
  file="$(mktemp "$1/$2-$3.XXXXXXXX.log")" || life_error '无法创建私有日志'
  life_private "$file" 600
  printf '%s' "$file"
)

# mnt.lock must keep its inode for flock. Narrow legacy files only after
# checking they are ordinary, owned and have no other names.
life_mnt_file() {
  life_plain "$1"
  if ! life_present "$1"; then
    (umask 077; set -C; : > "$1") 2>/dev/null || life_plain "$1"
  fi
  if [ "$(stat -c %a "$1")" != 600 ]; then chmod 600 "$1" || life_error '无法保护挂载状态文件'; fi
  life_private "$1" 600
}

# Keep exclusions and log redaction in sync. This pattern contains no values.
life_secret_pattern() {
  printf '%s' '(^|[[:space:]"@/.:])((extra-)?access-tokens|GH_TOKEN|GITHUB_TOKEN|NPM_TOKEN|_authToken|_auth|password|authorization)"?[[:space:]]*[:=]|-----BEGIN .*PRIVATE KEY-----|(gh[pousr]_|github_pat_)[[:alnum:]_]{12,}|https?://[^[:space:]/]+@'
}

# Drop the entire line, including values with spaces. Suppress multi-line
# private keys even if the producer terminates before printing the footer.
life_redact() {
  LC_ALL=C sed -uE -e '
    /-----BEGIN .*PRIVATE KEY-----/,/-----END .*PRIVATE KEY-----/c\
[已隐藏私钥]' -e "\\~$(life_secret_pattern)~Is/.*/[已隐藏敏感配置]/"
}

life_paths() {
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
}

life_init() {
  life_paths "$1"
  life_path "$life_root"
  case "$life_root/" in
    /nix/store/*) life_error '拒绝写入 Nix store' ;;
    "$(pwd -P)"/*) [ "${2:-}" = read ] || life_error '备份目录必须位于仓库之外' ;;
  esac
  if life_present "$life_root"; then life_state_dir "$life_root" read; fi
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
  life_error "类型、属主、链接数或权限异常（需要 $mode）：$p"
}

life_lock() {
  life_state_dir "$life_root"
  (umask 077; mkdir -p "$life_tx")
  life_private "$life_tx" 700
  if ! (umask 077; mkdir "$life_tx/writer.lock" 2>/dev/null); then
    if life_present "$life_tx/writer.lock"; then
      life_error "写入锁已存在。请确认无其他写入进程后核对 $life_tx/writer.lock"
    fi
    life_error "无法创建写入锁，请检查磁盘空间和目录权限：$life_tx"
  fi
  trap life_unlock EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  if [ "${1:-}" != uninstall ] && life_present "$life_removal"; then
    life_error '卸载尚未完成。请回到仓库运行 bash packages/roam.sh uninstall --resume --dry-run'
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
  LC_ALL=C grep -Eiq "$(life_secret_pattern)" "$1" || rc=$?
  [ "$rc" -le 1 ] || life_error '无法检查文件中的敏感字段'
  [ "$rc" = 0 ]
}

# path:./. includes ignored files. Check common credential names before
# passing the checkout to Nix. Never follow links or dump matching lines.
life_check_inputs() {
  local hit file
  hit="$(find . -xdev -name .git -prune -o \( -type f -o -type l \) \( \
    -name github-access-tokens.conf -o -name .git-credentials -o -name .netrc -o \
    -name .npmrc -o -name .pypirc -o -name id_rsa -o -name id_ed25519 -o \
    -name id_ecdsa -o -name '*.pem' -o -name '*.key' -o -name '*.p12' -o -name '*.pfx' -o -name .env -o \
    \( -name '.env.*' ! -name .env.example ! -name .env.sample \) \
    \) -print -quit)" || life_error '无法检查 flake 输入目录'
  [ -z "$hit" ] || life_error "请先将疑似凭据文件移出仓库：$hit"
  if [ -L .git ]; then life_error '请先核对仓库中的 .git 符号链接'; fi
  for file in meta.json flake.lock local.*.json nix.conf .git/config; do
    life_present "$file" || continue
    [ ! -L "$file" ] && [ -f "$file" ] || life_error "无法核对 flake 输入：$file"
    if life_sensitive "$file"; then life_error "flake 输入中发现敏感字段：$file"; fi
  done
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

# A stopped rename can leave an empty wrapper. Only a private, fully
# enumerable wrapper with an exact mktemp name can be reused or skipped.
life_empty_archive() (
  local dir="$1" entry
  [[ "${dir##*/}" =~ ^(restore-complete|restore-cancelled|uninstall-complete)\.[a-zA-Z0-9]{8}$ ]] || return 1
  life_private "$dir" 700
  if life_present "$dir/record"; then return 1; fi
  entry="$(find "$dir" -mindepth 1 -maxdepth 1 -print -quit)" || return 1
  [ -z "$entry" ]
)

# Called under the writer lock. Reinstall can run before GNU mv and jq.
life_archive() {
  local src="$1" prefix="$2" dir target=''
  for dir in "$life_tx/$prefix".*; do
    life_present "$dir" || continue
    if life_empty_archive "$dir"; then target="$dir"; break; fi
  done
  if [ -z "$target" ]; then
    target="$(mktemp -d "$life_tx/$prefix.XXXXXXXX")" || life_error '无法创建事务归档'
  fi
  life_private "$target" 700
  if life_present "$target/record"; then life_error '事务归档目标已占用'; fi
  if [ "$prefix" = uninstall-complete ]; then
    mv "$src" "$target/record" || life_error '卸载记录归档中断，请重新引导'
    echo "上次安装记录已保存到 $target/record"
  else
    mv -nT -- "$src" "$target/record" || life_error '恢复记录归档中断，请重试'
    if life_present "$src"; then life_error '事务归档目标已占用'; fi
  fi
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
    if life_present "$life_stage"; then life_error '上次安装仍有初始暂存，保留卸载回执，请先核对'; fi
    local old
    for old in "$life_install" "$life_root/baseline"; do
      if life_present "$old"; then
        if life_present "$life_removed/${old##*/}"; then life_error '上次卸载存档冲突'; fi
        mv "$old" "$life_removed/"
      fi
    done
    life_archive "$life_removed" uninstall-complete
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
