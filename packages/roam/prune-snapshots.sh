#!/usr/bin/env bash
# Shared reference inventory for snapshots and restore records. Never consult a saved path to choose
# an unlink target. Emit only verified IDs, digests and retention metadata.
# shellcheck disable=SC2154,SC2016
snapshot_entry() {
  local dir="$1" id="$2" item stamp epoch size inode digest
  backup_check "$dir" "$id"
  for item in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
    life_present "$item" || continue
    case "${item##*/}" in
      manifest.json|manifest.sha256|files) ;;
      *) life_error "快照含未知内容，停止清理：$id" ;;
    esac
  done
  stamp="$(jq -er '.created | select(test("^[0-9]{8}-[0-9]{6}\\z"))' "$dir/manifest.json")" ||
    life_error "快照创建时间异常：$id"
  epoch="$(date -d "${stamp:0:4}-${stamp:4:2}-${stamp:6:2} ${stamp:9:2}:${stamp:11:2}:${stamp:13:2}" +%s)" ||
    life_error "快照创建时间无效：$id"
  size="$(du -sx -B1 -- "$dir")" || life_error '无法统计快照'
  inode="$(stat -c '%d:%i' "$dir")" || life_error '无法确认快照目录'
  digest="$(life_sha "$dir/manifest.json")" || life_error '无法核对快照清单'
  jq -ce --arg digest "$digest" --arg inode "$inode" --argjson time "$epoch" \
    --argjson bytes "${size%%[[:space:]]*}" '
    {id,kind,$digest,$inode,$time,$bytes,
     purpose:(if .kind=="adopted" then "adopted"
       elif .purpose|IN("manual","pre-restore","pre-uninstall") then .purpose
       else "unknown" end)}' "$dir/manifest.json" || life_error '无法读取快照用途'
}

# An archived installation has its own baseline but shares the snapshots
# directory. In particular a restore from "baseline" may predate a reinstall.
snapshot_install() {
  local life_install="$1/installation.json" ref dir
  life_private "$life_install" 600
  ref="$(jq -ser --arg home "$HOME" --arg host "$life_host" --argjson uid "$EUID" '
    select(length==1) | .[0] | select(.version==1 and .home==$home and .host==$host and .uid==$uid
    and (.origin|IN("baseline","adopted"))) | .reference | select(type=="string")' "$life_install")" ||
    life_error '安装记录身份异常'
  if [ "$ref" = baseline ]; then
    dir="$1/baseline"
  else
    dir="$(restore_dir "$ref")" || life_error '安装记录中的快照编号无效'
  fi
  life_private "$dir" 700
  life_private "$dir/manifest.json" 600
  backup_check_record "$dir"
  jq -ce --arg digest "$(life_sha "$dir/manifest.json")" --slurpfile m "$dir/manifest.json" '
    select(.reference==$m[0].id and .origin==$m[0].kind and .manifestSha256==$digest) |
    {ref:.reference,hash:$digest,role:.origin}' "$life_install" || life_error '安装记录引用异常'
}

snapshot_transaction() {
  local dir="$1" type="$2" plan_file="$1/plan.json" digest record
  life_private "$dir" 700
  life_private "$plan_file" 600
  life_private "$dir/plan.sha256" 600
  digest="$(life_sha "$plan_file")" || life_error '无法读取事务'
  [ "$digest" = "$(cat "$dir/plan.sha256")" ] || life_error '事务摘要不符'
  if [ "$type" = restore ]; then
    jq -cse --arg home "$HOME" --arg host "$life_host" --argjson uid "$EUID" --arg digest "$digest" '
      select(length==1) | .[0] | select(.version==1 and .home==$home and .host==$host and .uid==$uid
        and .source!=.safety and (.steps|type=="string") and (.conflicts|type=="number")) |
      {ref:.source,hash:.sourceHash,role:"source",$digest},
      {ref:.safety,hash:.safetyHash,role:"pre-restore",$digest}' "$plan_file" ||
      life_error '恢复记录异常'
  else
    if [ "$type" = archive ]; then
      if life_present "$dir/baseline"; then snapshot_entry "$dir/baseline" baseline; fi
      snapshot_install "$dir"
      record="$dir/installation.json"
    else
      record="$life_install"
    fi
    life_private "$record" 600
    life_private "$dir/installation.sha256" 600
    [ "$(life_sha "$record")" = "$(cat "$dir/installation.sha256")" ] || life_error '卸载记录与安装记录不符'
    jq -cse --arg hash "$(life_sha "$record")" --arg digest "$digest" '
      select(length==1) | .[0] | select(.version==1 and .record==$hash and (.steps|type=="string")
        and (.others|type=="string" and length>0)) |
      {ref:.safety,hash:.hash,role:"pre-uninstall",$digest}' "$plan_file" ||
      life_error '卸载记录异常'
  fi
}

snapshot_catalog() {
  local dir name
  if life_present "$life_root/baseline"; then snapshot_entry "$life_root/baseline" baseline; fi
  for dir in "$life_root/snapshots/"*; do
    life_present "$dir" || continue
    name="${dir##*/}"
    [[ "$name" =~ ^[a-zA-Z0-9_-]+\.[a-zA-Z0-9]+$ ]] || life_error '快照名称异常'
    snapshot_entry "$dir" "$name"
  done
  if life_present "$life_install"; then snapshot_install "$life_root"; fi
  for dir in "$life_tx/"* "$life_tx"/.[!.]* "$life_tx"/..?*; do
    life_present "$dir" || continue
    name="${dir##*/}"
    case "$name" in
      writer.lock|initial) continue ;;
      restore.pending) snapshot_transaction "$dir" restore ;;
      uninstall.pending|uninstalled) snapshot_transaction "$dir" uninstall ;;
      restore-complete.*|restore-cancelled.*|uninstall-complete.*)
        life_private "$dir" 700
        if life_empty_archive "$dir"; then
          echo '保留空事务归档，请用 roam doctor --safety 核对' >&2
          continue
        fi
        case "$name" in
          uninstall-*) snapshot_transaction "$dir/record" archive ;;
          *) snapshot_transaction "$dir/record" restore ;;
        esac ;;
      prune-restore-*) life_error '恢复记录清理中断，请先核对 transactions/prune-restore-*，暂停清理快照和恢复记录' ;;
      prune-*)
        [[ "$name" =~ ^prune-[0-9]{8}-[0-9]{6}\.[a-zA-Z0-9]{8}$ ]] || life_error '清理暂存名称异常'
        life_private "$dir" 700
        echo "上次清理中断，保留 transactions/$name，请手动核对" >&2 ;;
      *) life_error '存在未识别的事务暂存，请先核对 transactions/' ;;
    esac
  done
}

snapshot_plan() {
  local now="$1" days="$2" keep="$3"
  # Check every edge by ID and digest before deciding what may expire.
  # References from old plans also protect v1 manifests without a purpose.
  snapshot_catalog | jq -cse --argjson now "$now" --argjson days "${days:-null}" --argjson keep "${keep:-null}" '
    map(select(has("id"))) as $items |
    map(select(has("ref"))) as $refs |
    if any($refs[]; . as $r | any($items[];
        .id==$r.ref and .digest==$r.hash and
        (if $r.role=="source" then true
         elif $r.role=="adopted" or $r.role=="baseline" then .kind==$r.role
         else .kind=="snapshot" and (.purpose=="unknown" or .purpose==$r.role) end)) | not)
    then error("快照引用缺失、摘要或用途不符") else . end |
    {refs:$refs, rows: [
      $items[] | select(.kind!="baseline") | . as $item |
      [$refs[] | select(.ref==$item.id) | .role] as $roles |
      if .purpose=="unknown" and ($roles|index("pre-restore")) then .purpose="pre-restore"
      elif .purpose=="unknown" and ($roles|index("pre-uninstall")) then .purpose="pre-uninstall"
      else . end |
      . + {reason:(
        if .kind=="adopted" then "接管"
        elif ($roles|length)>0 then "引用 " + ($roles|unique|join(","))
        elif .purpose=="unknown" or (.id|test("^[0-9]{8}-[0-9]{6}\\.[a-zA-Z0-9]{8}$")|not) then "旧版或未知"
        else null end)}
    ]} |
    .rows |= [ group_by([.purpose,.reason!=null])[] |
      ({"manual":[90,10],"pre-restore":[180,5],"pre-uninstall":[365,3]}[.[0].purpose]) as $policy |
      sort_by(.time,.id) | reverse | to_entries[] |
      .key as $index | .value |
      if .reason!=null then .
      elif $index<($keep // $policy[1]) then .reason="最低份数"
      elif .time>=($now-86400*($days // $policy[0])) then .reason="期限内"
      else .reason="清理" end
    ]'
}

snapshot_report() {
  local plan="$1" list="$2"
  jq -r --argjson list "$list" '
    "共 \(.rows|length) 份快照，受引用保护 \([.rows[]|select(.reason|startswith("引用"))]|length) 份",
    (.rows[] | select($list or .reason=="清理") | "  \(.reason)  \(.id)  \(.purpose)  \(.bytes) B"),
    (.rows | map(select(.reason=="清理")) |
      "候选快照 \(length) 份，预计释放 \(map(.bytes)|add // 0) B")' <<< "$plan"
}

# Detach a whole verified snapshot before removing any bytes. On failure
# leave private staging outside the live catalog for manual inspection.
snapshot_remove() (
  local id="$1" expected="$2" dir stage rows i digest item
  [[ "$id" =~ ^[0-9]{8}-[0-9]{6}\.[a-zA-Z0-9]{8}$ ]] || life_error '快照编号异常'
  dir="snapshots/$id"
  stage="transactions/prune-$id"
  prune_mount_guard
  life_private snapshots 700
  life_private transactions 700
  [ "$(snapshot_entry "$dir" "$id")" = "$expected" ] || life_error '快照已变化'
  if life_present "$stage"; then life_error '已有清理暂存'; fi
  if ! mv -nT -- "$dir" "$stage" || life_present "$dir"; then life_error '快照暂存失败'; fi
  [ "$(snapshot_entry "$stage" "$id")" = "$expected" ] || life_error '暂存快照已变化'
  cd -P -- "$stage" || life_error '无法进入清理暂存'
  # Derive numbered names from array offsets, never from a saved path.
  rows="$(jq -r '.files | to_entries[] | select(.value.blob!=null) |
    [.key,.value.sha256] | @tsv' manifest.json)" || life_error '无法复核暂存清单'
  while read -r i digest; do
    [ -n "$i" ] || continue
    [[ "$i" =~ ^[0-9]+$ ]] || life_error '暂存编号异常'
    life_private files 700
    life_private "files/$i" 600
    [ "$(life_sha "files/$i")" = "$digest" ] || life_error '暂存内容已变化'
    unlink "files/$i" || life_error '清理失败，请保留 transactions/prune-* 并检查'
  done <<< "$rows"
  rmdir files || life_error '无法清理快照目录'
  for item in manifest.sha256 manifest.json; do
    life_private "$item" 600
    unlink "$item" || life_error '无法清理暂存清单'
  done
  cd -P .. || life_error '无法返回事务目录'
  rmdir "prune-$id" || life_error '无法移除清理暂存'
)

# Uses dry/list/yes flags from cmd_prune; time and policy are passed explicitly.
prune_snapshots() {
  local now="$1" days="$2" keep="$3"
  local plan current targets row id answer removed=0
  require_jq
  echo "快照保留天数/最低份数  手动 ${days:-90}/${keep:-10}  恢复前 ${days:-180}/${keep:-5}  卸载前 ${days:-365}/${keep:-3}"
  plan="$(snapshot_plan "$now" "$days" "$keep")" || die '快照或引用校验失败，未删除'
  snapshot_report "$plan" "$list"
  if [ "$dry" = true ] || [ "$list" = true ]; then echo '只读预览，未删除文件'; return; fi
  targets="$(jq -c '.rows[] | select(.reason=="清理") | {id,kind,digest,inode,time,bytes,purpose}' <<< "$plan")"
  if [ -z "$targets" ]; then return 0; fi
  [ "$EUID" != 0 ] || die '请以普通用户清理自己的快照'
  if [ "$yes" = false ]; then
    printf '永久删除以上候选快照？[y/N] '
    read -r answer || answer=''
    case "$answer" in y|Y|yes|YES) ;; *) echo '已取消'; return ;; esac
  fi
  prune_lock
  current="$(snapshot_plan "$now" "$days" "$keep")" || die '无法复核快照和引用'
  [ "$current" = "$plan" ] || die '快照或引用已变化，未删除，请重新预览'
  while IFS= read -r row; do
    id="$(jq -er .id <<< "$row")"
    snapshot_remove "$id" "$row"
    removed=$((removed+1))
  done <<< "$targets"
  printf '已清理 %d 份快照\n' "$removed"
}
