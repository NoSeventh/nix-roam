#!/usr/bin/env bash
# Shared guards and top-level log cleanup. No saved manifest or
# user-supplied path is ever used to construct an unlink operand.
# shellcheck disable=SC2154
prune_usage() {
  cat <<'HELP'
用法：roam prune [--list | --dry-run] [--logs | --snapshots | --transactions | --migrations] [--older-than Nd] [--keep N] [--yes]
  无参数、--dry-run  只读预览，列出候选日志
  --list             只读统计空间与数量，加 --logs 仅统计日志
  --logs             仅清理历史运行日志，先预览并确认，--yes 可跳过确认
  --snapshots        单独按用途和引用清理快照。用 --dry-run 预览，--list 查看保护原因
  --transactions     仅清理已完成和已取消的恢复记录，各保留 180 天且至少 5 份
  --migrations       仅清理模块迁移备份，每个架构保留 180 天且至少 3 份
  --older-than Nd    仅考虑早于 N 天前的项目（快照按创建时间，其余按修改时间）
  --keep N           每类至少保留最新 N 份，天数和份数均为正整数
引导和回滚默认保留 90 天且至少 3 份，其他类别 30 天且至少 5 份。
快照默认保留天数和最低份数为手动 90/10、恢复前 180/5、卸载前 365/3。
保护基线、接管、被引用和用途不明的快照，保留卸载归档、未完成事务、mnt.log 和锁。
HELP
}

# Reject nested mounts, including same-device bind mounts that -xdev misses.
# mountinfo escapes backslashes and spaces. life_path rejects tabs/newlines.
prune_mount_guard() {
  local path slash='\134' space='\040' point seen=false
  path="${life_root//\\/$slash}"
  path="${path// /$space}"
  while read -r _ _ _ _ point _; do
    seen=true
    case "$point" in
      "$path"|"$path"/*) die '状态目录内存在挂载点，停止清理' ;;
    esac
  done < /proc/self/mountinfo || die '无法读取挂载表'
  [ "$seen" = true ] || die '挂载表为空'
}

# Produce only literal, allowlisted basenames. Other entries (including mnt.log)
# contribute to the protected totals without exposing their names or contents.
# Fields: name mtime device:inode size ctime allocated-blocks mode.
prune_records() {
  local pattern='./(linux|switch|rollback|doctor|mnt-start|mnt-stop)-[0-9]{8}-[0-9]{6}(\.[a-zA-Z0-9]{8})?\.log'
  find "$1" -maxdepth "$2" -regextype posix-extended -name '*.log' \
    \( -regex "$pattern" -type f -uid "$EUID" -links 1 -readable -writable ! -perm /7022 \
       -printf '%f %T@ %D:%i %s %C@ %b %m\n' -o -printf '- 0 - 0 0 %b -\n' \)
}

prune_plan() {
  local now="$1" days="$2" keep="$3"
  prune_records . 1 | sort -k2,2nr -k1,1r |
    TZ=UTC0 awk -v now="$now" -v days="$days" -v keep="$keep" '
      function valid_stamp(name, stamp, t) {
        sub(/^[a-z-]+/, "", name)
        stamp=substr(name,1,15)
        t=mktime(substr(stamp,1,4) " " substr(stamp,5,2) " " substr(stamp,7,2) " " \
                 substr(stamp,10,2) " " substr(stamp,12,2) " " substr(stamp,14,2))
        return strftime("%Y%m%d-%H%M%S",t)==stamp
      }
      {
        if ($1!="-" && !valid_stamp($1)) $1="-"
        kind=$1
        sub(/-[0-9].*/, "", kind)
        longterm=(kind=="linux" || kind=="rollback")
        age=days ? days : (longterm ? 90 : 30)
        floor_count=keep ? keep : (longterm ? 3 : 5)
        eligible=(kind!="-" && ++count[kind]>floor_count && $2<now-86400*age)
        print (eligible ? "delete" : "keep"), kind, $0
      }'
}

prune_report() {
  local plan="$1" list="$2"
  printf '运行日志（按修改时间，每类分别保留）\n'
  awk -v list="$list" '
    $1 {
      total[$2]++
      bytes[$2]+=$8*512
      if ($1=="delete") {
        drop[$2]++
        n++
        reclaim+=$8*512
        if (list=="false") print "  待清理", $3
      }
    }
    END {
      split("linux switch rollback doctor mnt-start mnt-stop -", names, " ")
      for (i=1; i<=7; i++) {
        k=names[i]
        if (total[k]) printf "  %s  共 %d  保留 %d  待清理 %d  占用 %.0f B\n",
          (k=="-" ? "其他或受保护日志" : k), total[k], total[k]-drop[k], drop[k], bytes[k]
      }
      printf "候选日志 %d 份，预计释放 %.0f B\n", n, reclaim
    }' <<< "$plan"
}

# Count entries in known state directories, never follow saved links.
prune_inventory() {
  local dir count size
  printf '历史数据（只统计，全部保留）\n'
  for dir in baseline snapshots transactions backups; do
    count=0
    size=0
    if life_present "$dir"; then
      [ ! -L "$dir" ] && [ -d "$dir" ] && [ -O "$dir" ] || die "目录异常：$dir"
      count="$(find "$dir" -mindepth 1 -maxdepth 1 -printf x | wc -c)" || die "无法统计 $dir"
      size="$(du -sx -B1 -- "$dir")" || die "无法统计 $dir"
      size="${size%%[[:space:]]*}"
      if [ "$dir" = baseline ]; then count=1; fi
    fi
    printf '  %s  %s 项  占用 %s B\n' "$dir" "$count" "$size"
  done
}

prune_lock() {
  prune_mount_guard
  life_init "$life_host" read
  [ . -ef "$life_root" ] || die '状态目录已变化，请重新预览'
  life_lock
  if life_present "$life_tx/initial"; then die '首次引导尚未完成，停止清理'; fi
}

prune_apply() {
  local plan="$1" now="$2" days="$3" keep="$4"
  local action kind row name current removed=0
  prune_lock
  current="$(prune_plan "$now" "$days" "$keep")" || die '无法复核日志清单'
  [ "$current" = "$plan" ] || die '日志清单已变化，未删除，请重新预览'
  while read -r action kind row; do
    [ "$action" = delete ] || continue
    name="${row%% *}"
    [[ "$name" = "$kind"-* && "$name" != */* ]] || die '日志名称异常'
    # doctor and mnt stop can still publish logs without the writer lock.
    current="$(prune_records "./$name" 0)" || die "无法复核 $name，已清理 $removed 份"
    [ "$current" = "$row" ] || die "日志已变化，停止清理，已清理 $removed 份"
    unlink "./$name" || die "删除失败，已清理 $removed 份，请重新预览"
    removed=$((removed + 1))
  done <<< "$plan"
  printf '已清理 %d 份运行日志\n' "$removed"
}

cmd_prune() (
  local mode='' dry=false yes=false list=false days='' keep='' now answer
  export LC_ALL=C
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --list) list=true ;;
      --dry-run) dry=true ;;
      --logs|--snapshots|--transactions|--migrations)
        [ -z "$mode" ] || die '清理类别不能混用或重复指定'
        mode="${1#--}" ;;
      --yes) yes=true ;;
      --older-than)
        [[ -z "$days" && "${2:-}" =~ ^[1-9][0-9]{0,4}d$ ]] || die '请指定一次 --older-than Nd（1 至 99999 天）'
        days="${2%d}"; shift ;;
      --keep)
        [[ -z "$keep" && "${2:-}" =~ ^[1-9][0-9]{0,4}$ ]] || die '请指定一次 --keep N（1 至 99999 份）'
        keep="$2"; shift ;;
      --help|-h) prune_usage; return ;;
      *) die 'prune 参数错误，请查看 roam prune --help' ;;
    esac
    shift
  done
  if [ "$list" = true ] && [ "$dry" = true ]; then die '--list 与 --dry-run 不能混用'; fi
  if [ "$yes" = true ] && { [ -z "$mode" ] || [ "$dry" = true ] || [ "$list" = true ]; }; then
    die '--yes 只能用于实际清理，请单独指定一个类别'
  fi
  life_paths "$(standalone_target)"
  life_path "$life_root"
  if ! life_present "$life_root"; then
    case "$mode" in
      snapshots) echo '尚无状态目录，候选快照 0 份' ;;
      transactions) echo '尚无状态目录，候选恢复记录 0 份' ;;
      migrations) echo '尚无状态目录，候选迁移备份 0 份' ;;
      *) echo '尚无状态目录，候选日志 0 份' ;;
    esac
    return
  fi
  prune_mount_guard
  life_init "$life_host" read
  cd -P -- "$life_root" || die '无法进入状态目录'
  # Pin the directory for relative lookups, including deletion after confirmation.
  [ -r . ] && [ . -ef "$life_root" ] || die '无法核对状态目录'
  now="$(date +%s)" || die "无法读取时间"
  case "$mode" in
    snapshots) prune_snapshots "$now" "$days" "$keep"; return ;;
    transactions|migrations) prune_history "$mode" "$now" "$days" "$keep"; return ;;
  esac
  local plan
  echo "引导和回滚各保留 ${days:-90} 天、至少 ${keep:-3} 份，其他类别各保留 ${days:-30} 天、至少 ${keep:-5} 份。"
  plan="$(prune_plan "$now" "$days" "$keep")" || die '无法扫描运行日志'
  if [ "$list" = true ] && [ -z "$mode" ]; then prune_inventory; fi
  prune_report "$plan" "$list"
  if [ -z "$mode" ] || [ "$list" = true ] || [ "$dry" = true ]; then
    echo '只读预览，未删除文件'
    return
  fi
  if ! grep -q '^delete ' <<< "$plan"; then return 0; fi
  [ "$EUID" != 0 ] || die '请以普通用户清理自己的日志'
  if [ "$yes" = false ]; then
    printf '永久删除以上候选日志？[y/N] '
    read -r answer || answer=''
    case "$answer" in y|Y|yes|YES) ;; *) echo '已取消'; return ;; esac
  fi
  prune_apply "$plan" "$now" "$days" "$keep"
)
