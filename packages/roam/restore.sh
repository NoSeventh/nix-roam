#!/usr/bin/env bash
# Restore only verified regular files. Never use saved targets, shell code
# or generation paths as commands. Globals are shared with lifecycle.sh.
# shellcheck disable=SC2034,SC2154
restore_usage() {
  cat <<'HELP'
用法：roam restore --list
      roam restore <编号|baseline> [--dry-run] [--replace 相对路径]... [--yes]
      roam restore --resume [--dry-run] [--yes]
      roam restore --cancel [--dry-run] [--yes]
默认补齐缺失的普通文件。仅 --replace 可授权替换指定的普通文件。
不删除文件、不写入托管路径、不激活世代。存在冲突时，实际执行返回 2。
HELP
}

restore_confirm() {
  local answer
  if [ "$yes" = true ]; then return 0; fi
  printf '%s [y/N] ' "$1"
  read -r answer || answer=''
  case "$answer" in y|Y|yes|YES) ;; *) echo '已取消，未继续写入。'; exit 0 ;; esac
}

restore_dir() {
  if [ "$1" = baseline ]; then
    printf '%s' "$life_root/baseline"
  elif [[ "$1" =~ ^[A-Za-z0-9_-]+\.[A-Za-z0-9]+$ ]]; then
    printf '%s' "$life_root/snapshots/$1"
  else
    life_error '无效的备份编号'
  fi
}

# Map a key to a locally defined destination. No arbitrary paths from JSON.
restore_target() {
  local scope="$1" name="$2" f
  case "$scope" in
    home)
      for f in "${life_home_paths[@]}"; do
        if [ "$name" = "$f" ]; then printf '%s' "$HOME/$f"; return 0; fi
      done ;;
    repo)
      if [ "$name" = "local.$life_host.json" ]; then
        printf '%s' "$repo/local.$life_host.json"
        return 0
      fi ;;
  esac
  life_error "不允许恢复的目标：$scope/$name"
}

restore_current() {
  local dest="$1" path="$2"
  life_path "${dest%/*}"
  if [ -n "$active" ] && life_present "$active/home-files/$path"; then
    echo managed
  elif [ -L "$dest" ]; then echo link
  elif [ ! -e "$dest" ]; then echo absent
  elif [ ! -f "$dest" ] || [ ! -O "$dest" ] || [ "$(stat -c %h "$dest")" != 1 ]; then echo protected
  elif life_sensitive "$dest"; then echo excluded
  else
    local mode digest
    mode="$(stat -c %a "$dest")"
    digest="$(life_sha "$dest")"
    printf '%s:%s' "$mode" "$digest"
  fi
}

restore_payload() {
  local blob="$1" path="$2" mode="$3" digest="$4"
  life_private "$blob" 600
  if ! [[ "$mode" =~ ^[0-7]{1,3}$ ]] || (( (8#$mode & 0400) == 0 )); then
    life_error "不支持的文件权限：$path"
  fi
  [ "$(life_sha "$blob")" = "$digest" ] || life_error "恢复源已变化：$path"
  if life_sensitive "$blob"; then life_error "拒绝恢复含敏感字段的文件：$path"; fi
  if [ "$path" = "local.$life_host.json" ]; then
    jq -se --arg host "$life_host" --slurpfile registry "$repo/modules/registry.json" '
      ($registry|length)==1 and $registry[0].version==2 and ($registry[0].modules|type=="array") and
      length==1 and (.[0] | type=="object" and
        (if has("host") then .host==$host else true end) and
        (if has("layout") then .layout=="scenarios-v1" else true end) and
        (.modules | type=="array") and
        all(.modules[]; type=="string" and test("^[a-z][a-z0-9-]*$")) and
        ((.modules - [$registry[0].modules[].name]) | length==0))' "$blob" >/dev/null 2>&1 ||
      life_error '备份中的本机选配或模块注册表无效，未恢复'
  fi
}

restore_hint() {
  local saved link number
  saved="$(jq -r '.generation // "-"' "$source_dir/manifest.json")"
  if [ "$saved" = "$active" ]; then
    echo '托管配置由当前 Home Manager 世代维护。需要重新应用时请核对选配后运行 roam switch。'
    return
  fi
  for link in "${XDG_STATE_HOME:-$HOME/.local/state}"/nix/profiles/home-manager-*-link; do
    [ -L "$link" ] || continue
    if [ "$(readlink -f "$link")" = "$saved" ]; then
      number="${link##*/home-manager-}"
      number="${number%-link}"
      if [[ "$number" =~ ^[0-9]+$ ]]; then
        echo "托管配置可用 roam rollback --list 核对历史世代，再单独运行 roam rollback $number。"
        return
      fi
    fi
  done
  echo '未匹配本地历史世代。托管配置请核对检出和选配，运行 roam check --build 后再决定是否切换。'
}

restore_plan() {
  local entries i scope path kind mode digest dest current choice request
  local skipped=0 same=0 matched=' ' managed=false
  entries="$(jq -r '.files | to_entries[] | [.key,.value.scope,.value.path,.value.type,.value.mode,.value.sha256] | @tsv' "$source_dir/manifest.json")"
  while IFS=$'\t' read -r i scope path kind mode digest; do
    case "$scope:$path" in
      managed:*) managed=true; skipped=$((skipped + 1)); continue ;;
      candidate:*|migration:*|repo:flake.lock) skipped=$((skipped + 1)); continue ;;
    esac
    dest="$(restore_target "$scope" "$path")"
    if [ "$kind" != file ]; then
      case "$kind" in
        link) echo "跳过    $path（备份为链接）" ;;
        excluded) echo "跳过    $path（备份未保存敏感内容）" ;;
      esac
      skipped=$((skipped + 1))
      continue
    fi
    current="$(restore_current "$dest" "$path")"
    case "$current" in
      "$mode:$digest") same=$((same + 1)); matched="$matched$path "; continue ;;
      managed) managed=true; echo "跳过    $path（Home Manager 托管）"; skipped=$((skipped + 1)); continue ;;
      absent) choice=补齐 ;;
      *:*) if [[ "$replace" = *" $path "* ]]; then choice=替换; else choice=冲突; fi ;;
      *) choice=冲突 ;;
    esac
    if [ "$choice" = 冲突 ]; then
      conflicts=$((conflicts + 1))
      case "$current" in
        *:*) echo "保留    $path（内容或权限不同，如需替换请加 --replace $path）" ;;
        link) echo "保留    $path（目标为符号链接）" ;;
        excluded) echo "保留    $path（当前文件含敏感字段）" ;;
        *) echo "保留    $path（文件类型、属主或硬链接异常）" ;;
      esac
      continue
    fi
    restore_payload "$source_dir/files/$i" "$path" "$mode" "$digest"
    if [ "$scope" = repo ] && [ "$current" != absent ] &&
       jq -e '.layout=="scenarios-v1"' "$dest" >/dev/null 2>&1 &&
       ! jq -e '.layout=="scenarios-v1"' "$source_dir/files/$i" >/dev/null; then
      life_error '当前选配已迁移，不能以未标记的旧版选配覆盖。请按模块名调整。'
    fi
    matched="$matched$path "
    echo "$choice    $path"
    steps="$steps$i $current"$'\n'
    total=$((total + 1))
  done <<< "$entries"
  # Only names in the fixed destination list can match an explicit request.
  for request in $replace; do
    [[ "$matched" = *" $request "* ]] || life_error "无法替换指定文件：$request"
  done
  echo "计划 $total 项，已一致 $same 项，冲突 $conflicts 项，跳过 $skipped 项。"
  if [ "$managed" = true ] || [ -n "$active" ]; then restore_hint; fi
}

# Bind every write to one source entry and the state seen before confirmation.
# Preflight the entire set against the verified safety snapshot before writing.
restore_rows() {
  jq -er --arg steps "$steps" --slurpfile old "$safety_dir/manifest.json" '
    .files as $files |
    ($steps | split("\n") | map(select(length>0) | split(" "))) as $items |
    select(($items | length)>0 and ($items|unique_by(.[0])|length)==($items|length)) |
    [$items[] | select(length==2 and (.[0]|test("^(0|[1-9][0-9]*)$"))) |
      .[1] as $expected | $files[.[0]|tonumber] as $f |
      select($f.type=="file") |
      $old[0].files[] | select(.scope==$f.scope and .path==$f.path) |
      select((.type=="absent" and $expected=="absent") or
             (.type=="file" and $expected==(.mode+":"+.sha256))) |
      [$f.blob,$f.scope,$f.path,$f.mode,$f.sha256,$expected]] |
    select(length==($items|length)) | .[] | @tsv' "$source_dir/manifest.json" ||
    life_error '恢复前快照与确认过的文件状态不符，停止写入'
}

restore_begin() {
  local snapshot_id tmp
  backup_create snapshot "$active" false pre-restore
  safety_dir="$life_root/snapshots/$snapshot_id"
  echo "恢复前安全快照 $snapshot_id"
  [ "$(life_sha "$source_dir/manifest.json")" = "$source_sha" ] || life_error '恢复清单已变化'
  rows="$(restore_rows)"
  tmp="$(mktemp -d "$life_tx/restore.XXXXXXXX")"
  jq -n --arg source "$wanted" --arg sourceHash "$source_sha" --arg safety "$snapshot_id" \
    --arg safetyHash "$(life_sha "$safety_dir/manifest.json")" --arg repo "$repo" --arg active "$active" \
    --arg host "$life_host" --arg home "$HOME" --argjson uid "$EUID" --arg steps "$steps" \
    --argjson conflicts "$conflicts" '{version:1,$source,$sourceHash,$safety,$safetyHash,
    $repo,$active,$host,$home,$uid,$steps,$conflicts}' > "$tmp/plan.json"
  life_sha "$tmp/plan.json" > "$tmp/plan.sha256"
  mv -nT -- "$tmp" "$life_pending"
  [ ! -e "$tmp" ] || life_error '已有未完成的恢复'
  echo '若恢复中断，请运行 roam restore --resume --dry-run 查看进度。'
}

restore_load() {
  local plan="$life_pending/plan.json" safety
  life_present "$life_pending" || life_error '没有未完成的恢复'
  life_private "$life_pending" 700
  life_private "$plan" 600
  life_private "$life_pending/plan.sha256" 600
  [ "$(life_sha "$plan")" = "$(cat "$life_pending/plan.sha256")" ] || life_error '恢复记录校验失败'
  jq -se --arg repo "$repo" --arg home "$HOME" --arg host "$life_host" --argjson uid "$EUID" '
    length==1 and (.[0] | .version==1 and .repo==$repo and .home==$home and .host==$host and
    .uid==$uid and (.conflicts|type=="number") and (.steps|type=="string"))' "$plan" >/dev/null ||
    life_error '恢复记录不属于当前检出、用户或架构'
  wanted="$(jq -er .source "$plan")"
  safety="$(jq -er .safety "$plan")"
  source_dir="$(restore_dir "$wanted")"
  safety_dir="$(restore_dir "$safety")"
  echo "未完成的恢复 $wanted，安全快照 $safety"
  if [ "$action" = cancel ]; then return 0; fi
  [ "$(jq -r .active "$plan")" = "$active" ] || life_error '激活世代已改变，拒绝续做'
  backup_read verify "$wanted"
  backup_read verify "$safety"
  [ "$(life_sha "$source_dir/manifest.json")" = "$(jq -r .sourceHash "$plan")" ] &&
    [ "$(life_sha "$safety_dir/manifest.json")" = "$(jq -r .safetyHash "$plan")" ] ||
    life_error '恢复源或安全快照与中断时不符'
  steps="$(jq -r .steps "$plan")"
  conflicts="$(jq -r .conflicts "$plan")"
  rows="$(restore_rows)"
}

restore_archive() {
  local dir
  dir="$(mktemp -d "$life_tx/restore-$1.XXXXXXXX")"
  mv -T -- "$life_pending" "$dir/record"
}

# Work in the destination directory, create parents one at a time and
# refuse symlink components. Never redirect into an existing config.
restore_write() (
  local dest="$1" path="$2" blob="$3" mode="$4" digest="$5" expected="$6"
  local parent="${dest%/*}" name="${dest##*/}" tmp current part
  life_path "$parent"
  # Descend from a known base, never via a symlink in a newly created subtree.
  if [ "$path" = "local.$life_host.json" ]; then
    cd -P -- "$repo"
  else
    cd -P -- "$HOME"
    while [[ "$path" = */* ]]; do
      part="${path%%/*}"
      if ! life_present "$part"; then mkdir -- "$part"; fi
      [ ! -L "$part" ] || life_error '父目录被替换成链接'
      cd -P -- "./$part"
      path="${path#*/}"
    done
    path="$2"
  fi
  if [ "$PWD" != "$parent" ] || [ ! . -ef "$parent" ]; then life_error "父目录已变化：$path"; fi
  tmp="$(mktemp "./.$name.roam.XXXXXXXX")"
  trap 'rm -f -- "$tmp"' EXIT
  cat "$blob" > "$tmp"
  [ "$(life_sha "$tmp")" = "$digest" ] || life_error "写入校验失败：$path"
  chmod "$mode" "$tmp"
  current="$(restore_current "$dest" "$path")"
  [ "$current" = "$expected" ] && [ "$active" = "$(life_generation)" ] ||
    life_error "目标或世代已变化，停止恢复：$path"
  if [ "$expected" = absent ]; then
    mv -nT -- "$tmp" "./$name"
    [ ! -e "$tmp" ] || life_error "目标已出现，未覆盖：$path"
  else
    mv -T -- "$tmp" "./$name"
  fi
  trap - EXIT
)

restore_apply() {
  local phase="$1" i scope path mode digest expected dest current marker
  while IFS=$'\t' read -r i scope path mode digest expected; do
    dest="$(restore_target "$scope" "$path")"
    marker="$life_pending/done.$i"
    restore_payload "$source_dir/files/$i" "$path" "$mode" "$digest"
    current="$(restore_current "$dest" "$path")"
    if [ "$current" = "$mode:$digest" ]; then
      echo "已完成  $path"
    elif life_present "$marker" || [ "$current" != "$expected" ]; then
      life_error "目标已发生变化，拒绝覆盖：$path"
    elif [ "$phase" = preview ]; then
      if [ "$expected" = absent ]; then echo "待补齐  $path"; else echo "待替换  $path"; fi
      continue
    else
      restore_write "$dest" "$path" "$source_dir/files/$i" "$mode" "$digest" "$expected"
      [ "$(restore_current "$dest" "$path")" = "$mode:$digest" ] || life_error "恢复后校验失败：$path"
      echo "已恢复  $path"
    fi
    if [ "$phase" = write ] && ! life_present "$marker"; then
      (set -C; : > "$marker")
    fi
  done <<< "$rows"
}

cmd_restore() (
  set -eu
  umask 077
  local action=start yes=false dry=false wanted='' replace=' ' conflicts=0 total=0 steps='' rows=''
  local repo active source_dir source_sha safety_dir
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help) restore_usage; return 0 ;;
      --list|--resume|--cancel)
        [ "$action" = start ] || die 'restore 操作不能组合'
        action="${1#--}" ;;
      --dry-run) dry=true ;;
      --yes|-y) yes=true ;;
      --replace)
        shift
        [ "$#" -gt 0 ] && [[ "$1" =~ ^[A-Za-z0-9_./-]+$ ]] || die '--replace 需要单个相对路径'
        replace="$replace$1 " ;;
      -*) die "restore 参数错误：$1" ;;
      *) [ -z "$wanted" ] || die '仅支持一个备份编号'; wanted="$1" ;;
    esac
    shift
  done
  if [ "$action" != start ] && { [ -n "$wanted" ] || [ "$replace" != ' ' ]; }; then die '此操作不接受编号或替换选项'; fi
  if [ "$action" = list ]; then
    [ "$yes$dry" = falsefalse ] || die '--list 不接受其他参数'
    cmd_backup --list
    if life_present "$(state_dir)/transactions/restore.pending"; then echo '存在未完成的恢复，请用 --resume --dry-run 查看。'; fi
    return 0
  fi
  require_jq
  repo_check
  [ "$(id -un)" = "$(meta_username)" ] || die '当前用户与 meta.json 不符，拒绝恢复'
  repo="$(pwd -P)"
  life_init "$(standalone_target)"
  active=''
  if [ "$action" != cancel ]; then
    active="$(life_generation)"
    if [ -n "$active" ] && [ ! -d "$active/home-files" ]; then
      life_error '无法识别实际激活世代，拒绝恢复'
    fi
  fi
  if [ "$action" = start ]; then
    source_dir="$(restore_dir "$wanted")"
    if life_present "$life_pending"; then life_error '请先用 --resume 继续或 --cancel 结束已有恢复'; fi
    backup_read verify "$wanted"
    source_sha="$(life_sha "$source_dir/manifest.json")"
    restore_plan
    if [ "$dry" = true ]; then echo '预览结束，未写入文件。'; return 0; fi
    if [ "$total" = 0 ]; then
      if [ "$conflicts" = 0 ]; then return 0; fi
      return 2
    fi
    restore_confirm '创建安全快照并执行以上恢复？'
    life_lock
    [ "$(life_generation)" = "$active" ] || life_error '激活世代已改变，请重新预览'
    restore_begin
  else
    if [ "$dry" = false ]; then life_lock recovery; fi
    restore_load
    if [ "$action" = cancel ]; then
      echo '结束本次恢复，保留已完成的修改及安全快照。'
      if [ "$dry" = false ]; then restore_confirm '确认结束？'; restore_archive cancelled; fi
      return 0
    fi
    restore_apply preview
    if [ "$dry" = true ]; then return 0; fi
    restore_confirm '继续执行剩余恢复？'
  fi
  restore_apply write
  restore_archive complete
  echo "恢复完成，保留 $conflicts 项冲突。未切换世代。选配变化后请先运行 roam check。"
  if [ "$conflicts" != 0 ]; then return 2; fi
)
