#!/usr/bin/env bash
# Closed restore journals and pre-migration copies. Never use a path from JSON.
# shellcheck disable=SC2154,SC2016
history_migration() {
  local id="$1" file="backups/$1" arch stat digest
  [[ "$id" =~ ^local\.(x86_64-linux|aarch64-linux)\.json\.[a-zA-Z0-9]{8}$ ]] ||
    life_error '迁移备份名称异常'
  arch="${BASH_REMATCH[1]}"
  life_private "$file" 600
  if life_sensitive "$file"; then life_error '迁移备份含敏感字段'; fi
  stat="$(stat -c '%Y %b %d:%i:%s:%y:%z' "$file")" || life_error '无法核对迁移备份'
  digest="$(life_sha "$file")" || life_error '无法读取迁移备份'
  # The migration copies the original unmarked selection verbatim. Old
  # module names need not exist in the current registry.
  jq -cse --arg id "$id" --arg group "$arch" --arg digest "$digest" --arg stat "$stat" '
    select(length==1) | .[0] |
    select(type=="object" and (has("layout")|not) and ((has("host")|not) or .host==$group)
      and (.modules|type=="array")
      and all(.modules[]; type=="string" and test("^[a-z][a-z0-9-]*\\z"))) |
    ($stat|split(" ")) as $s |
    {$id,$group,$digest,$stat,time:($s[0]|tonumber),bytes:(($s[1]|tonumber)*512)}
  ' "$file" 2>/dev/null || life_error '迁移备份格式或架构异常'
}

history_record() {
  local id="$1" dir="$2" record="$2/record" group item name markers='' digest stamp size
  [[ "$id" =~ ^restore-(complete|cancelled)\.[a-zA-Z0-9]{8}$ ]] || life_error '恢复记录名称异常'
  group="${BASH_REMATCH[1]}"
  life_private "$dir" 700
  life_private "$record" 700
  for item in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
    life_present "$item" || continue
    [ "$item" = "$record" ] || life_error '恢复记录含未知内容'
  done
  for item in "$record"/* "$record"/.[!.]* "$record"/..?*; do
    life_present "$item" || continue
    name="${item##*/}"
    case "$name" in plan.json|plan.sha256) continue ;; esac
    [[ "$name" =~ ^done\.(0|[1-9][0-9]*)$ ]] || life_error '恢复记录含未知标记'
    life_private "$item" 600
    [ ! -s "$item" ] || life_error '恢复进度标记非空'
    markers="$markers${name#done.} "
  done
  life_private "$record/plan.json" 600
  life_private "$record/plan.sha256" 600
  digest="$(life_sha "$record/plan.json")" || life_error '无法读取恢复记录'
  [ "$digest" = "$(cat "$record/plan.sha256")" ] || life_error '事务摘要不符'
  # The wrapper is created on completion/cancellation. Rename changes only
  # its ctime, so pin its inode + mtime and all internal metadata.
  stamp="$(stat -c '%Y %d:%i:%y' "$dir" && stat -c '%d:%i:%s:%y:%z' "$record" "$record"/*)" ||
    life_error '无法核对恢复记录'
  size="$(du -sx -B1 -- "$dir")" || life_error '无法统计恢复记录'
  jq -cse --arg id "$id" --arg group "$group" --arg digest "$digest" --arg stamp "$stamp" \
    --argjson bytes "${size%%[[:space:]]*}" --arg markers "$markers" '
    select(length==1) | .[0].steps | split("\n") | map(select(length>0)) |
    select(all(.[];test("^(0|[1-9][0-9]*) (absent|[0-7]+:[a-f0-9]{64})\\z"))) |
    map(split(" ")[0]) as $steps | ($markers|split(" ")|map(select(length>0))) as $done |
    select(($steps|length)==($steps|unique|length) and ($done-$steps)==[]
      and ($group=="cancelled" or ($steps-$done)==[])) |
    {$id,$group,$digest,$stamp,$bytes,markers:$done,time:($stamp|split(" ")[0]|tonumber)}
  ' "$record/plan.json" 2>/dev/null || life_error '恢复步骤和进度标记不一致'
}

history_catalog() {
  local mode="$1" now="$2" days="$3" keep="$4" item id
  if [ "$mode" = transactions ]; then
    # Bind the plan to the complete set of verified references, including
    # installations archived by an earlier uninstall.
    snapshot_plan "$now" "$days" "$keep" || life_error '快照或引用校验失败'
    for item in transactions/restore-{complete,cancelled}.*; do
      life_present "$item" || continue
      id="${item##*/}"
      [[ "$id" =~ ^restore-(complete|cancelled)\.[a-zA-Z0-9]{8}$ ]] || continue
      if life_empty_archive "$item"; then continue; fi
      history_record "$id" "$item"
    done
  else
    life_present backups || return 0
    life_state_dir "$life_root/backups" read
    [ -r backups ] && [ -x backups ] || life_error '无法访问迁移备份目录'
    for item in backups/local.*.json.*; do
      life_present "$item" || continue
      id="${item##*/}"
      [[ "$id" =~ ^local\.(x86_64-linux|aarch64-linux)\.json\.[a-zA-Z0-9]{8}$ ]] || continue
      history_migration "$id"
    done
  fi
}

history_plan() {
  local mode="$1" now="$2" days="$3" keep="$4" minimum=5
  if [ "$mode" = migrations ]; then minimum=3; fi
  history_catalog "$mode" "$now" "$days" "$keep" | jq -cse --argjson now "$now" --argjson days "${days:-180}" --argjson keep "${keep:-$minimum}" '
    {snapshots:(map(select(has("refs")))[0]), rows:[
      map(select(has("id"))) | group_by(.group)[] | sort_by(.time,.id) | reverse |
      to_entries[] | .key as $index | .value |
      .reason=(if $index<$keep then "最低份数"
        elif .time>=($now-86400*$days) then "期限内" else "清理" end)
    ]}'
}

history_remove() (
  local mode="$1" id="$2" expected="$3" dir stage item markers
  prune_mount_guard
  if [ "$mode" = migrations ]; then
    life_state_dir "$life_root/backups" read
    [ "$(history_migration "$id")" = "$expected" ] || life_error '迁移备份已变化'
    unlink "backups/$id" || life_error '移除迁移备份失败'
    return
  fi
  life_private transactions 700
  dir="transactions/$id"
  stage="transactions/prune-$id"
  [ "$(history_record "$id" "$dir")" = "$expected" ] || life_error '恢复记录已变化'
  if life_present "$stage"; then life_error '已有恢复记录清理暂存'; fi
  if ! mv -nT -- "$dir" "$stage" || life_present "$dir"; then life_error '暂存恢复记录失败'; fi
  [ "$(history_record "$id" "$stage")" = "$expected" ] || life_error '暂存恢复记录已变化'
  cd -P -- "./$stage/record" || life_error '无法进入恢复记录暂存'
  markers="$(jq -r '.markers[]' <<< "$expected")" || life_error '无法核对进度标记'
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    [[ "$item" =~ ^[0-9]+$ ]] || life_error '未知标记'
    life_private "done.$item" 600
    [ ! -s "done.$item" ] || life_error '进度标记已变化'
    unlink "done.$item" || life_error '恢复记录清理中断，请保留暂存'
  done <<< "$markers"
  for item in plan.sha256 plan.json; do
    life_private "$item" 600
    unlink "$item" || life_error '恢复记录清理中断，请保留暂存'
  done
  cd -P ../.. || life_error '无法返回事务目录'
  rmdir "prune-$id/record" "prune-$id" || life_error '无法移除恢复记录暂存'
)

# Uses dry/list/yes flags from cmd_prune; mode, time and policy are passed explicitly.
prune_history() {
  local mode="$1" now="$2" days="$3" keep="$4"
  local label minimum plan current targets row id answer removed=0
  require_jq
  if [ "$mode" = transactions ]; then
    label=恢复记录
    minimum=5
    echo '仅清理已完成和已取消的恢复记录。移除记录会解除其引用，本次不删除快照。'
  else
    label=迁移备份
    minimum=3
    echo '仅清理按架构分组的模块迁移备份。保留当前选配和快照。'
  fi
  echo "每类保留 ${days:-180} 天、至少 ${keep:-$minimum} 份。"
  plan="$(history_plan "$mode" "$now" "$days" "$keep")" || die "$label 校验失败，未删除"
  jq -r --arg label "$label" --argjson list "$list" '
    (.rows[] | select($list or .reason=="清理") | "  \(.reason)  \(.id)  \(.bytes) B"),
    (.rows | map(select(.reason=="清理")) |
      "候选\($label) \(length) 份，预计释放 \(map(.bytes)|add // 0) B")' <<< "$plan"
  if [ "$dry" = true ] || [ "$list" = true ]; then echo '只读预览，未删除文件'; return; fi
  targets="$(jq -c '.rows[] | select(.reason=="清理") | del(.reason)' <<< "$plan")"
  if [ -z "$targets" ]; then return 0; fi
  [ "$EUID" != 0 ] || die '请以普通用户清理自己的历史数据'
  if [ "$yes" = false ]; then
    printf '永久删除以上候选%s？[y/N] ' "$label"
    read -r answer || answer=''
    case "$answer" in y|Y|yes|YES) ;; *) echo '已取消'; return ;; esac
  fi
  prune_lock
  current="$(history_plan "$mode" "$now" "$days" "$keep")" || die "无法复核$label"
  [ "$current" = "$plan" ] || die "$label 或引用已变化，未删除，请重新预览"
  while IFS= read -r row; do
    id="$(jq -er .id <<< "$row")"
    history_remove "$mode" "$id" "$row"
    removed=$((removed+1))
  done <<< "$targets"
  printf '已清理 %d 份%s\n' "$removed" "$label"
}
