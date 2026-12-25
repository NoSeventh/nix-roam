#!/usr/bin/env bash
# The live generation defines the targets. A backup may supply bytes for a
# target, never a command, a link destination or an arbitrary home path.
# shellcheck disable=SC2034,SC2154

uninstall_usage() {
  cat <<'HELP'
用法：roam uninstall [--dry-run] [--resume] [--yes]
在仓库根预览并确认，移除本用户当前 nix-roam 的 profile 项及匹配链接。
保留 Nix、独立安装的 Home Manager、历史世代、备份、仓库和本机选配。
中断时回到原检出，运行 bash packages/roam.sh uninstall --resume --dry-run。
HELP
}

# Pin the tools before removing the package that supplies them. For recovery
# require a numbered HM registration even if current-home is already gone.
uninstall_generation() {
  local link
  [[ "$gen" =~ ^/nix/store/[a-z0-9]{32}-home-manager-generation$ ]] &&
    [ -x "$gen/home-path/bin/roam" ] && [ -x "$gen/activate" ] ||
    life_error '当前世代不属于 nix-roam，拒绝卸载'
  for link in "$profiles"/home-manager-*-link; do
    [[ "${link##*/}" =~ ^home-manager-[0-9]+-link$ ]] || continue
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$gen" ]; then
      package="$(readlink "$gen/home-path")"
      tree="$(readlink "$gen/home-files")"
      [[ "$package" =~ ^/nix/store/[a-z0-9]{32}-home-manager-path$ &&
         "$tree" =~ ^/nix/store/[a-z0-9]{32}-home-manager-files$ ]] ||
        life_error '无法确认世代的文件和软件包来源'
      export PATH="$package/bin:$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"
      return
    fi
  done
  life_error '未找到对应的本地 Home Manager 世代'
}

uninstall_owner() {
  local previous link
  backup_read verify "$reference"
  [ "$(life_sha "$life_install")" = "$record_hash" ] || life_error '安装记录已变化'
  backup_check_record "$source_dir"
  if [ ! -f "$gen/nix-roam-scenarios-v1" ]; then
    jq -e --arg gen "$gen" '.generation==$gen and .origin=="adopted"' "$life_install" >/dev/null ||
      life_error '缺少 nix-roam 世代标记'
    grep -qF 'appended by nix-roam; safe to remove' "$gen/activate" ||
      life_error '缺少 nix-roam 世代标记，且不是已接管的旧世代'
  fi
  previous="$(jq -r '.previousGeneration // empty' "$life_install")"
  if [ -n "$previous" ]; then
    for link in "$profiles"/home-manager-*-link; do
      [[ "${link##*/}" =~ ^home-manager-([0-9]+)-link$ ]] || continue
      if [ -L "$link" ] && [ "$(readlink "$link")" = "$previous" ] && [ -x "$link/activate" ]; then
        life_error "安装前已有独立世代。请先核对 roam rollback --list，再单独运行 roam rollback ${BASH_REMATCH[1]}"
      fi
    done
    life_error '安装前已有独立 Home Manager，找不到原世代。请先从原配置恢复，未解除管理'
  fi
}

# Use the mount table only. Never stat the mount point or unmount for --yes.
uninstall_mounts() {
  local mounts target
  mounts="$(findmnt -rn --nocanonicalize --output TARGET)" || life_error '无法读取挂载表'
  for target in "$HOME/mnt/juno" "$mnt_mount_point"; do
    [[ "$target" != *[[:space:]]* && "$target" != *\\* ]] || life_error '无法安全核对挂载点名称'
    if grep -Fxq -- "$target" <<< "$mounts"; then
      life_error "挂载仍在使用：$target。核对 roam mnt status，确认后单独执行 roam mnt stop"
    fi
  done
}

uninstall_profile() {
  local manifest="$HOME/.nix-profile/manifest.json" other
  [ -L "$HOME/.nix-profile" ] && [ "$(readlink "$HOME/.nix-profile")" = "$profiles/profile" ] &&
    [ -L "$profiles/profile" ] && [ -f "$manifest" ] ||
    life_error '无法确认用户 profile，拒绝卸载'
  # The other entries can contain private URLs. Retain only a digest.
  other="$(jq -scSe 'select(length==1) | .[0] | select(.version==3 and (.elements|type=="object")) |
    .elements | del(."home-manager-path")' "$manifest" | sha256sum)" ||
    life_error '需要可验证的 Nix JSON profile'
  other="${other%% *}"
  if [ -z "$others" ]; then others="$other"; fi
  [ "$others" = "$other" ] || life_error '其他 profile 条目已变化，请核对'
  if jq -e --arg pkg "$package" '.elements."home-manager-path" | .active and .storePaths==[$pkg]' "$manifest" >/dev/null; then
    attached=true
  elif [ "$resume" = true ] && jq -e '.elements | has("home-manager-path") | not' "$manifest" >/dev/null; then
    attached=false
  else
    life_error 'home-manager-path 与实际激活世代不符'
  fi
}

uninstall_check() {
  local pointer
  uninstall_owner
  uninstall_mounts
  uninstall_profile
  for pointer in "$current" "$profiles/home-manager"; do
    life_path "${pointer%/*}"
    if ! life_present "$pointer" && [ "$attached" = false ]; then continue; fi
    [ -L "$pointer" ] && [ "$(readlink -f "$pointer")" = "$gen" ] ||
      life_error '登记世代与实际激活记录不一致'
  done
}

# Compare literal bytes including the leading newline emitted by session.nix.
# Refuse duplicates, partial markers, binary input and locally edited blocks.
# shellcheck disable=SC2016  # These are literal fragments of the rc files.
uninstall_strip() {
  local path="$1" dest="$HOME/$1" body header block extra='nix-roam session|appended by nix-roam|hm-session-vars.sh'
  case "$path" in
    .bashrc)
      body='if [ -f "$HOME/.config/nix-roam/bashrc" ] && [ -r "$HOME/.config/nix-roam/bashrc" ]; then
  . "$HOME/.config/nix-roam/bashrc"
fi'
      extra="$extra|nix-roam/bashrc" ;;
    .zshrc)
      header='# Home Manager session variables (appended by nix-roam; safe to remove)'
      body='if [ -f "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then
  . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
fi' ;;
    .config/fish/config.fish)
      header='# Home Manager session env (appended by nix-roam; safe to remove)'
      body='if type -q bass
  bass source $HOME/.nix-profile/etc/profile.d/hm-session-vars.sh
else
  fish_add_path -g $HOME/.nix-profile/bin
end' ;;
    *) return 1 ;;
  esac
  case "$(life_loader "$dest")" in
    marked) block=$'\n# >>> nix-roam session >>>\n'"$body"$'\n# <<< nix-roam session <<<\n' ;;
    legacy)
      [ "$path" != .bashrc ] || return 1
      block=$'\n'"$header"$'\n'"$body"$'\n' ;;
    *) return 1 ;;
  esac
  jq -Rsj 'select(index("\u0000")==null)' "$dest" | cmp -s - "$dest" || return 1
  jq -Rsje --arg block "$block" --arg extra "$extra" '
    select(contains($block)) | split($block) | select(length==2) | join("") |
    select(test($extra)|not)' "$dest"
}

uninstall_link() {
  [ -L "$HOME/$1" ] && readlink -n "$HOME/$1" | cmp -s - <(printf '%s' "$tree/$1")
}

# Restrict every pass (including resume) to the immutable tree plus previously
# moved Git config and the session loaders. Do not walk the user's HOME.
uninstall_files() {
  local phase="$1" path dest row blob mode digest expected action tmp kind item names loader
  local active=''
  names="$(cd "$tree" && find . \( -type f -o -type l \) -printf '%P\n')"
  names="$(printf '%s\n' "$names" .bashrc .gitconfig .zshrc .config/fish/config.fish | LC_ALL=C sort -u)"
  while IFS= read -r path; do
    [[ "$path" =~ ^[a-zA-Z0-9_./@+-]+$ && "$path" != *..* ]] || life_error '世代文件名异常'
    dest="$HOME/$path"
    life_path "${dest%/*}"
    row=''
    if [ "$reference" = baseline ]; then
      row="$(jq -r --arg path "$path" '.files[] | select(.path==$path and (.scope=="home" or .scope=="managed")) |
        [.type,.mode,.sha256,(.blob // "-"),.loader] | @tsv' "$source_dir/manifest.json")"
    fi
    IFS=$'\t' read -r kind mode digest blob loader <<< "$row"
    action=''
    if life_present "$tree/$path" && uninstall_link "$path"; then
      action="unlink"
    elif [ "$path" = .bashrc ] || [ "$path" = .zshrc ] || [ "$path" = .config/fish/config.fish ]; then
      expected="$(restore_current "$dest" "$path")"
      if [[ "$expected" = *:* && ( "$reference" != baseline || "$loader" = - ) ]] &&
          uninstall_strip "$path" >/dev/null; then
        action="strip:$expected"
      elif life_present "$dest"; then echo "保留    $path（无可确认的完整加载段）"
      elif [ "$phase" != plan ]; then action=absent; fi
    elif life_present "$dest"; then
      echo "保留    $path（路径已由用户接管）"
    elif [ "$path" = .gitconfig ] || [ "$phase" != plan ]; then
      action=absent
    fi
    if [ "$phase" = plan ]; then
      case "$kind" in
        excluded|link) echo "原件需手动核对    $path（基线为 $kind）" ;;
      esac
      if [ "$kind" = file ] && [[ "$action" = unlink || "$action" = absent ]]; then
        restore_payload "$source_dir/files/$blob" "$path" "$mode" "$digest"
        echo "还原    $path"
        action=restore
      elif [ "$action" = unlink ]; then
        echo "解除    $path"
      elif [[ "$action" = strip:* ]]; then
        echo "移除加载段    $path"
      else continue; fi
      steps="$steps$path $action"$'\n'
      continue
    fi
    item="$(awk -v key="$path" '$1==key {print $2}' <<< "$steps")"
    [ -n "$item" ] || continue
    if [ "$phase" = preview ]; then
      case "$item:$action" in
        restore:unlink|restore:absent) echo "待还原  $path" ;;
        unlink:unlink) echo "待解除  $path" ;;
        strip:*) if [ "$item" = "$action" ]; then echo "待移除加载段  $path"; fi ;;
      esac
      continue
    fi
    case "$item" in
      unlink|restore)
        if [ "$action" = unlink ]; then
          uninstall_link "$path" && [ -z "$(life_generation)" ] || life_error "链接或世代变化：$path"
          unlink -- "$dest"
        elif [ "$action" != absent ]; then continue; fi
        if [ "$item" = restore ] && [ "$kind" = file ]; then
          restore_payload "$source_dir/files/$blob" "$path" "$mode" "$digest"
          restore_write "$dest" "$path" "$source_dir/files/$blob" "$mode" "$digest" absent
          echo "已还原  $path"
        fi ;;
      strip:*)
        [ "$action" = "$item" ] || continue
        tmp="$(mktemp "$life_removal/loader.XXXXXXXX")"
        uninstall_strip "$path" > "$tmp"
        restore_write "$dest" "$path" "$tmp" "${expected%%:*}" "$(life_sha "$tmp")" "$expected"
        rm "$tmp"
        echo "已移除加载段  $path" ;;
    esac
  done <<< "$names"
}

uninstall_begin() {
  local snapshot_id tmp
  backup_create snapshot "$gen" false pre-uninstall
  backup_check "$life_root/snapshots/$snapshot_id" "$snapshot_id"
  echo "卸载前安全快照 $snapshot_id"
  tmp="$(mktemp -d "$life_tx/uninstall.XXXXXXXX")"
  printf '%s\n' "$gen" > "$tmp/generation"
  jq -n --arg gen "$gen" --arg repo "$repo" --arg record "$record_hash" --arg safety "$snapshot_id" \
    --arg hash "$(life_sha "$life_root/snapshots/$snapshot_id/manifest.json")" \
    --arg steps "$steps" --arg others "$others" \
    '{version:1,$gen,$repo,$record,$safety,$hash,$steps,$others}' > "$tmp/plan.json"
  life_sha "$tmp/plan.json" > "$tmp/plan.sha256"
  printf '%s\n' "$record_hash" > "$tmp/installation.sha256"
  mv -nT -- "$tmp" "$life_removal"
  [ ! -e "$tmp" ] || life_error '已有未完成的卸载'
  echo '如果中断，请在此检出运行 bash packages/roam.sh uninstall --resume --dry-run'
}

uninstall_load() {
  local plan="$life_removal/plan.json" safety dir
  life_private "$plan" 600
  life_private "$life_removal/plan.sha256" 600
  life_private "$life_removal/installation.sha256" 600
  [ "$(life_sha "$plan")" = "$(cat "$life_removal/plan.sha256")" ] &&
    [ "$record_hash" = "$(cat "$life_removal/installation.sha256")" ] ||
    life_error '卸载记录校验失败'
  jq -se --arg gen "$gen" --arg repo "$repo" --arg record "$record_hash" '
      length==1 and (.[0] | .version==1 and .gen==$gen and .repo==$repo and .record==$record
      and (.steps|type=="string") and (.others|type=="string" and length>0))' "$plan" >/dev/null ||
    life_error '卸载记录校验失败，或用户、安装记录、检出已变化'
  safety="$(jq -er .safety "$plan")"
  dir="$(restore_dir "$safety")"
  backup_check "$dir" "$safety"
  [ "$(life_sha "$dir/manifest.json")" = "$(jq -r .hash "$plan")" ] || life_error '安全快照已变化'
  jq -e --arg gen "$gen" '.kind=="snapshot" and .generation==$gen' "$dir/manifest.json" >/dev/null ||
    life_error '卸载前安全快照不匹配'
  others="$(jq -r .others "$plan")"
  steps="$(jq -r .steps "$plan")"
  echo "已核对卸载前安全快照 $safety"
}

uninstall_detach() {
  local pointer
  if [ "$attached" = true ]; then
    nix --extra-experimental-features 'nix-command flakes' profile remove --offline \
      --profile "$profiles/profile" home-manager-path
    resume=true
    uninstall_profile
    [ "$attached" = false ] || life_error '未能移除 home-manager-path'
  fi
  # Keep the numbered links as GC roots. Never expire generations or run GC.
  for pointer in "$profiles/home-manager" "$current"; do
    if life_present "$pointer"; then
      life_path "${pointer%/*}"
      [ -L "$pointer" ] && [ "$(readlink -f "$pointer")" = "$gen" ] ||
        life_error '世代已变化，停止卸载'
      unlink -- "$pointer"
    fi
  done
  uninstall_files apply
  uninstall_profile
  [ "$attached" = false ] && [ -z "$(life_generation)" ] || life_error '卸载后世代状态异常'
  cmd_native bash -lc 'command -v bash >/dev/null'
  nix --version
  mv -nT -- "$life_removal" "$life_removed"
  [ ! -d "$life_removal" ] || life_error '未能保存卸载记录'
  echo "已解除 nix-roam 管理，记录保存在 $life_removed。请重开终端核对登录和 Nix 路径，当前 Bash 可先执行 hash -r。"
}

cmd_uninstall() (
  set -eu
  umask 077
  local dry=false yes=false resume=false gen reference record_hash source_dir repo
  local state="${XDG_STATE_HOME:-$HOME/.local/state}" profiles current package tree
  local steps='' others='' attached tool
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help) uninstall_usage; return 0 ;;
      --dry-run) dry=true ;;
      --yes|-y) yes=true ;;
      --resume) resume=true ;;
      *) die "uninstall 参数错误：$1" ;;
    esac
    shift
  done
  repo_check
  [ "$EUID" != 0 ] && [ ! -e /etc/NIXOS ] || die '仅支持普通用户的独立 Linux Nix 环境'
  repo="$(pwd -P)"
  life_path "$HOME"
  life_init "$(standalone_target)"
  profiles="$state/nix/profiles"
  current="$state/home-manager/gcroots/current-home"
  life_path "$profiles"
  life_path "${current%/*}"
  if life_present "$life_pending"; then life_error '请先继续或取消未完成的恢复'; fi
  if life_present "$life_removed"; then
    life_check_removed
    if life_present "$current" || life_present "$profiles/home-manager"; then life_error '卸载后出现新世代，请先核对'; fi
    echo '已卸载，无需重复操作。'
    return 0
  fi
  life_present "$life_install" || life_error '没有安装记录。旧安装请先核对 bash packages/roam.sh backup --adopt --dry-run'
  if [ "$resume" = true ]; then
    life_private "$life_removal" 700
    life_private "$life_removal/generation" 600
    gen="$(cat "$life_removal/generation")"
  else
    if life_present "$life_removal"; then life_error '已有未完成的卸载，请用 --resume --dry-run'; fi
    gen="$(life_generation)"
  fi
  uninstall_generation
  require_jq
  [ "$(id -un)" = "$(meta_username)" ] || die '当前用户与 meta.json 不符，拒绝卸载'
  jq -e --arg home "$HOME" '(.homeDirectory // ("/home/" + .username))==$home' meta.json >/dev/null ||
    die '家目录与 meta.json 不符，拒绝卸载'
  reference="$(jq -er .reference "$life_install")"
  source_dir="$(restore_dir "$reference")"
  record_hash="$(life_sha "$life_install")"
  if [ "$resume" = true ]; then uninstall_load; fi
  uninstall_check
  for tool in nix cmp unlink awk env mv; do
    command -v "$tool" >/dev/null || life_error "缺少卸载所需的 $tool"
  done
  native_lookup bash >/dev/null || life_error '需要宿主 Bash'
  echo "解除 $gen 的用户配置和 home-manager-path，保留 Nix、独立软件、世代、目录、选配与备份。"
  if [ "$reference" != baseline ]; then echo '接管安装没有原始基线，请手动核对历史候选文件。'; fi
  echo '卸载后如找不到 nix，请检查 ~/.nix-profile/bin 和 /nix/var/nix/profiles/default/bin。'
  if [ "$resume" = false ]; then uninstall_files plan; else uninstall_files preview; fi
  if [ "$dry" = true ]; then echo '预览结束，未写入文件。'; return 0; fi
  restore_confirm '按上述计划卸载？'
  if [ "$resume" = true ]; then
    life_lock uninstall
    life_private "$life_removal" 700
    uninstall_load
  else
    life_lock
    uninstall_check
    uninstall_begin
  fi
  uninstall_check
  uninstall_detach
)
