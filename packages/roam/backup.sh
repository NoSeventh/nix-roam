#!/usr/bin/env bash
# Shared after build with bootstrap. Only inspect the generation tree, never
# walk the user's config, mounts, cache or profile to discover backup data.
# shellcheck disable=SC2034,SC2154
backup_inventory() {
  local gen="$1" rel names tree
  if [ -z "$gen" ] || [ ! -d "$gen/home-files" ]; then return 0; fi
  tree="$(readlink -f "$gen/home-files")"
  if [ -L "$gen/home-files" ] && [[ "$tree" != /nix/store/*-home-manager-files ]]; then
    life_error '无法识别世代的 home-files 链接'
  fi
  names="$(cd "$tree" && find . \( -type f -o -type l \) -printf '%P\n')"
  while IFS= read -r rel; do
    case "$rel" in
      .config/nix/*|.config/git/config|.config/fish/config.fish|*..*|*token*|*secret*|*credential*) continue ;;
      .config/*) ;;
      *) continue ;;
    esac
    [[ "$rel" =~ ^[a-zA-Z0-9_./@+-]+$ ]] || continue
    life_capture managed "$rel" "$HOME/$rel"
  done <<< "$names"
}

backup_history() {
  local rel f
  for rel in "${life_home_paths[@]}"; do
    for f in "$HOME/$rel".bak-* "$HOME/$rel".backup; do
      life_present "$f" || continue
      [[ "$f" = *.backup || "$f" =~ \.bak-[0-9]{8}-[0-9]{6}$ ]] || continue
      life_capture candidate "${f#"$HOME/"}" "$f"
    done
  done
  life_path "$life_root/backups"
  for f in "$life_root/backups/local.$life_host.json."*; do
    [ ! -L "$f" ] && [ -f "$f" ] || continue
    [[ "${f##*/}" =~ ^local\.[a-z0-9_-]+\.json\.[A-Za-z0-9]+$ ]] || continue
    life_capture migration "${f##*/}" "$f"
  done
}

backup_manifest() {
  local dir="$1" kind="$2" name="$3" gen="$4"
  jq -Rn --arg kind "$kind" --arg id "$name" --arg gen "$gen" --arg purpose "${5:-manual}" '
    [inputs | split("\t")] as $rows | $rows[0] as $h |
    {version:1, kind:$kind, id:$id, uid:($h[0]|tonumber), host:$h[1], home:$h[2],
     created:$h[3], generation:$h[4], hadNix:($h[5]=="yes"), hadHomeManager:($h[6]=="yes"),
     git:$h[7], inventoryGeneration:$gen, files:($rows[1:] | to_entries | map(
       .key as $i | .value |
       {scope:.[0],path:.[1],type:.[2],mode:.[3],sha256:.[4],loader:.[5],
        blob:(if .[4]=="-" then null else $i end)}
     ))} + (if $kind=="snapshot" then {purpose:$purpose} else {} end)' "$dir/index" > "$dir/manifest.json"
  life_sha "$dir/manifest.json" > "$dir/manifest.sha256"
  rm "$dir/index"
}

# Never use a manifest path or link target to open a file. Reconstruct
# numbered blob names from array offsets after checking the schema.
backup_check() {
  local dir="$1" id="$2" rows i digest blob count=0 found=0
  life_private "$dir" 700
  life_private "$dir/files" 700
  life_private "$dir/manifest.json" 600
  life_private "$dir/manifest.sha256" 600
  [ "$(life_sha "$dir/manifest.json")" = "$(cat "$dir/manifest.sha256")" ] ||
    life_error "清单校验失败：$id"
  rows="$(jq -sre --arg id "$id" --arg host "$life_host" --arg home "$HOME" --argjson uid "$EUID" '
    select(length==1) | .[0] |
    select(.version==1 and .uid==$uid and .host==$host and .home==$home and .id==$id
      and (if $id=="baseline" then .kind=="baseline" else (.kind=="snapshot" or .kind=="adopted") end)
      and (.files|type=="array" and length>0)
      and ([.files[] | [.scope,.path]] | unique | length)==(.files|length)) |
    .files | to_entries |
    select(all(.[]; .key as $i | .value |
      (.scope|IN("home","repo","managed","candidate","migration")) and
      (.path|test("^[A-Za-z0-9_.@+-]+(/[A-Za-z0-9_.@+-]+)*$") and
        (split("/")|all(.[]; .!="." and .!=".."))) and
      (.mode|test("^(-|[0-7]{1,4})$")) and
      (if .type=="file" or .type=="link" then .blob==$i and (.sha256|test("^[0-9a-f]{64}$"))
       else (.type|IN("absent","directory","excluded")) and .blob==null and .sha256=="-" end))) |
    .[] | [.key,.value.sha256] | @tsv' "$dir/manifest.json")" || life_error "清单格式或身份不符：$id"
  while IFS=$'\t' read -r i digest; do
    [ "$digest" != - ] || continue
    blob="$dir/files/$i"
    life_private "$blob" 600
    [ "$(life_sha "$blob")" = "$digest" ] || life_error "备份内容损坏：$id 文件 $i"
    count=$((count + 1))
  done <<< "$rows"
  for blob in "$dir/files/"* "$dir/files/".[!.]* "$dir/files/"..?*; do
    if life_present "$blob"; then found=$((found + 1)); fi
  done
  [ "$found" = "$count" ] || life_error "备份中有未知文件：$id"
}

# Call only after backup_read has verified the referenced manifest.
backup_check_record() {
  jq -e --arg user "$(id -un)" --slurpfile manifest "$1/manifest.json" '
      .user==$user and (.generation|type=="string" and length>0) and
      (if .origin=="baseline" then .reference=="baseline" and
        (.previousGeneration // "-")==$manifest[0].generation
       else .generation==$manifest[0].generation end)' "$life_install" >/dev/null ||
    life_error '安装记录与原始环境不一致'
}

backup_install_record() (
  umask 077
  local dir="$1" gen="$2" tmp
  if life_present "$life_install"; then life_error '安装记录已存在'; fi
  tmp="$(mktemp "$life_tx/record.XXXXXXXX")"
  jq --arg gen "$gen" --arg user "$(id -un)" --arg recorded "$(date +%Y%m%d-%H%M%S)" \
    --arg zsh "$(life_loader "$HOME/.zshrc")" --arg fish "$(life_loader "$HOME/.config/fish/config.fish")" \
    --arg digest "$(life_sha "$dir/manifest.json")" '
    {version,uid,user:$user,host,home,recorded:$recorded,loaders:{zsh:$zsh,fish:$fish},origin:.kind,reference:.id,manifestSha256:$digest,
     generation:$gen, previousGeneration:(if .kind=="baseline" and .generation!="-" then .generation else null end)}' \
    "$dir/manifest.json" > "$tmp"
  mv -nT "$tmp" "$life_install"
  [ ! -e "$tmp" ] || life_error '未覆盖已有安装记录'
)

backup_publish() {
  local kind="$1" id="$2" gen="$3" dest="$4"
  backup_manifest "$life_stage" "$kind" "$id" "$gen" "${5:-manual}"
  backup_check "$life_stage" "$id"
  mv -nT "$life_stage" "$dest"
  [ ! -e "$life_stage" ] || life_error '备份目标已存在，未覆盖'
  printf '已保存 %s %s\n' "$kind" "$dest"
}

# Rebuild the exact pre-Nix index from the verified v1 baseline. Only the
# fixed prefix was in initial/. Managed paths were added after the build.
# shellcheck disable=SC2016
backup_initial_index() {
  jq -er --args '
    $ARGS.positional as $paths | ($paths|length) as $n |
    select((.files|length)>=$n) |
    . as $m | select(all(range($n); . as $i |
      $m.files[$i].path==$paths[$i] and
      $m.files[$i].scope==(if $i<$n-2 then "home" else "repo" end))) |
    ([.uid,.host,.home,.created,.generation,
      (if .hadNix then "yes" else "no" end),
      (if .hadHomeManager then "yes" else "no" end),.git] | join("\t")),
    (.files[:$n][] | [.scope,.path,.type,.mode,.sha256,.loader] | join("\t"))
  ' "${life_home_paths[@]}" flake.lock "local.$life_host.json" < "$life_root/baseline/manifest.json"
}

# A previous run may have stopped after publishing baseline, between two
# unlinks, or just before rmdir. Verify every survivor before removing any.
backup_initial_remainder() (
  local action="$1" raw="$life_tx/initial" index hash item i=0 digest count=0
  local -a blobs
  life_private "$raw" 700
  backup_check "$life_root/baseline" baseline
  if life_present "$life_install"; then
    backup_check_record "$life_root/baseline"
    jq -se --arg digest "$(life_sha "$life_root/baseline/manifest.json")" \
      --arg home "$HOME" --arg host "$life_host" --argjson uid "$EUID" '
      length==1 and (.[0] | .version==1 and .home==$home and .host==$host and .uid==$uid
        and .origin=="baseline" and .reference=="baseline" and .manifestSha256==$digest)
    ' "$life_install" >/dev/null || life_error '安装记录未指向当前基线，保留暂存'
  fi
  index="$(backup_initial_index)" || life_error '基线与初始记录的固定条目不符'
  hash="$(printf '%s\n' "$index" | sha256sum)" || life_error '无法核对初始记录'
  hash="${hash%% *}"
  unset GLOBIGNORE
  shopt -s dotglob nullglob
  for item in "$raw"/*; do
    case "${item##*/}" in
      index)
        life_private "$item" 600
        [ "$(life_sha "$item")" = "$hash" ] || life_error '初始索引与基线不符' ;;
      complete)
        life_private "$item" 600
        [ "$(cat "$item")" = "$hash" ] && [ "$(stat -c %s "$item")" = 64 ] ||
          life_error '初始摘要与基线不符' ;;
      files) life_private "$item" 700 ;;
      *) life_error '初始暂存含未知内容' ;;
    esac
  done
  set -- "$raw/files/"*
  {
    read -r _
    while IFS=$'\t' read -r _ _ _ _ digest _; do
      item="$raw/files/$i"
      if life_present "$item"; then
        life_private "$item" 600
        [ "$digest" != - ] && [ "$(life_sha "$item")" = "$digest" ] ||
          life_error '初始文件与基线不符'
        blobs[count]="$item"
        count=$((count + 1))
      fi
      i=$((i + 1))
    done
  } <<< "$index"
  [ "$count" = "$#" ] || life_error '初始暂存含未知文件'
  if [ "$count" -gt 0 ] && { ! life_present "$raw/index" || ! life_present "$raw/complete"; }; then
    life_error '初始暂存缺少索引或摘要，保留现场'
  fi
  if [ "$action" != finish ]; then return 0; fi
  for item in "${blobs[@]+"${blobs[@]}"}" "$raw/index" "$raw/complete"; do
    life_present "$item" || continue
    life_private "$item" 600
    rm -- "$item" || life_error '初始暂存收尾中断，请重新引导'
  done
  if life_present "$raw/files"; then rmdir "$raw/files" || life_error '初始文件目录非空'; fi
  rmdir "$raw" || life_error '初始暂存目录非空'
)

# Called only with the newly built profile on PATH, before moving dotfiles.
backup_finish_initial() (
  umask 077
  local gen="$1" raw="$life_tx/initial" life_stage life_count=0 life_preview=false
  local scope name kind mode digest loader src
  if ! life_present "$raw"; then
    if ! life_present "$life_install" && life_present "$life_root/baseline"; then
      backup_check "$life_root/baseline" baseline
    fi
    return 0
  fi
  if life_present "$life_root/baseline"; then
    backup_initial_remainder finish
    return
  fi
  if life_present "$life_install"; then life_error '已有安装记录但缺少初始基线，请保留暂存'; fi
  life_check_initial
  life_stage="$(mktemp -d "$life_tx/build.XXXXXXXX")"
  mkdir "$life_stage/files"
  cat "$raw/index" > "$life_stage/index"
  {
    read -r _
    while IFS=$'\t' read -r scope name kind mode digest loader; do
      if [ "$digest" != - ]; then
        src="$raw/files/$life_count"
        life_private "$src" 600
        cat "$src" > "$life_stage/files/$life_count"
      fi
      life_count=$((life_count + 1))
    done
  } < "$raw/index"
  backup_inventory "$gen"
  backup_publish baseline baseline "$gen" "$life_root/baseline"
  backup_initial_remainder finish
)

backup_read() {
  local action="$1" want="$2" id dir any=false anchor=''
  if life_present "$life_install"; then
    anchor="$(jq -ser --arg host "$life_host" --arg home "$HOME" --argjson uid "$EUID" '
      select(length==1) | .[0] | select(.version==1 and .host==$host and .home==$home and .uid==$uid
      and (.origin|IN("baseline","adopted"))) | .reference | select(type=="string" and length>0)' \
      "$life_install")" || life_error '安装记录无效或不属于当前环境'
  fi
  for dir in "$life_root/baseline" "$life_root/snapshots/"*; do
    life_present "$dir" || continue
    id="${dir##*/}"
    if [ "$dir" != "$life_root/baseline" ]; then
      [[ "$id" =~ ^[A-Za-z0-9_-]+\.[A-Za-z0-9]+$ ]] || life_error '快照名称异常'
    fi
    if [ -n "$want" ] && [ "$id" != "$want" ]; then continue; fi
    any=true
    life_private "$dir" 700
    life_private "$dir/manifest.json" 600
    if [ "$action" = list ]; then
      jq -r '[.id,.kind,.created,(.files|length)]|@tsv' "$dir/manifest.json"
    else
      backup_check "$dir" "$id"
      if [ "$anchor" = "$id" ]; then
        jq -e --arg hash "$(life_sha "$dir/manifest.json")" --arg kind "$(jq -r .kind "$dir/manifest.json")" \
          '.origin==$kind and .manifestSha256==$hash' "$life_install" >/dev/null || life_error '安装记录与备份不符'
        anchor=''
      fi
      printf '校验通过 %s\n' "$id"
    fi
  done
  if [ -z "$want" ] && life_present "$life_tx/initial"; then
    echo '首次引导暂存尚未清理，请检查引导日志。' >&2
    if [ "$action" = verify ]; then
      if life_present "$life_root/baseline"; then backup_initial_remainder check
      else life_check_initial; fi
    fi
  fi
  if [ "$action" = verify ] && [ -z "$want" ] && [ -n "$anchor" ]; then life_error '安装记录对应的备份缺失'; fi
  if [ "$any" = false ]; then
    if [ "$action" = verify ]; then life_error '未找到可校验的备份'; fi
    echo '尚无备份'
  fi
}

# Caller holds the shared writer lock unless this is a read-only preview.
# Return the verified snapshot ID to the caller, including pre-restore saves.
backup_create() {
  local action="$1" active="$2" life_preview="$3" life_stage='' life_count=0 dest
  if [ "$life_preview" = true ]; then
    life_fixed
  else
    if [ "$action" = adopted ] && life_present "$life_install"; then life_error "安装记录已更新，请重新预览"; fi
    mkdir -p "$life_root/snapshots"
    life_private "$life_root/snapshots" 700
    life_stage="$(mktemp -d "$life_tx/$(date +%Y%m%d-%H%M%S).XXXXXXXX")"
    life_start
  fi
  backup_inventory "$active"
  if [ "$action" = adopted ]; then backup_history; fi
  if [ "$life_preview" = true ]; then echo '预览结束，未写入文件。'; return 0; fi
  [ "$active" = "$(life_generation)" ] || life_error '备份期间激活世代发生变化，未发布快照，请重试'
  snapshot_id="${life_stage##*/}"
  dest="$life_root/snapshots/$snapshot_id"
  backup_publish "$action" "$snapshot_id" "$active" "$dest" "${4:-manual}"
  if [ "$action" = adopted ]; then backup_install_record "$dest" "$active"; fi
}

cmd_backup() (
  set -eu
  umask 077
  local action=snapshot want='' life_preview=false active snapshot_id
  case "${1:-}" in
    --help|-h) echo '用法：roam backup [--dry-run] [--adopt] | --list | --verify [编号]'; return 0 ;;
    --list) action=list; shift ;;
    --verify) action=verify; shift
      if [ "$#" -gt 0 ]; then want="$1"; shift; fi ;;
    *) while [ "$#" -gt 0 ]; do
         case "$1" in
           --adopt) action=adopted ;;
           --dry-run) life_preview=true ;;
           *) die "backup 参数错误：$1" ;;
         esac
         shift
       done ;;
  esac
  [ "$#" = 0 ] || die 'backup 参数过多'
  require_jq
  if [ "$action" = list ] || [ "$action" = verify ]; then
    life_init "$(standalone_target)" read
    backup_read "$action" "$want"
    return
  fi
  repo_check
  life_init "$(standalone_target)"
  active="$(life_generation)"
  if [ "$action" = adopted ]; then
    if life_present "$life_install"; then
      backup_read verify ''
      echo '已有安装记录，未重复接管'
      return 0
    fi
    if life_present "$life_root/baseline" || life_present "$life_tx/initial"; then life_error '已有引导记录，请先完成引导'; fi
    [ -n "$active" ] && [ -x "$active/home-path/bin/roam" ] || life_error '未识别到已激活的旧版 nix-roam'
    echo '旧版接管仅记录当前状态。candidate 为待核对的历史文件，安装前状态未知。'
  fi
  if [ "$life_preview" = false ]; then life_lock; fi
  backup_create "$action" "$active" "$life_preview"
)

backup_after_install() {
  if [ -d "$life_root/baseline" ] && ! life_present "$life_install"; then
    backup_install_record "$life_root/baseline" "$1"
  fi
}
