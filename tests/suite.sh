#!/usr/bin/env bash
# 离线回归测试的唯一清单与调度器，只定义函数。tests/run-all.sh 和
# tests/roam-functions.sh 加载本文件。被测脚本一律按入口所在目录解析，不在意
# 当前工作目录，每个脚本在独立 Bash 进程中运行。
#
# 清单每行为“分组 脚本”，行序即默认完整运行的顺序。不扫描目录：新增离线测试
# 脚本时在此登记，并同步 tests/scheduler.sh 中独立写死的预期清单。

# 按执行顺序输出“分组 脚本”。
suite_plan() {
  cat <<'PLAN'
core roam-core.sh
core roam-generations.sh
core roam-portability.sh
core roam-native.sh
lifecycle roam-backup.sh
lifecycle roam-restore.sh
lifecycle roam-uninstall.sh
safety roam-safety.sh
safety roam-prune.sh
safety roam-snapshots.sh
safety roam-history.sh
core roam-inputs.sh
core roam-operations.sh
modules roam-modules.sh
core roam-mnt.sh
repository prepush-gate.sh
repository prepush-snapshots.sh
repository completion-harness.sh
repository repo-references.sh
bootstrap bootstrap-helpers.sh
bootstrap bootstrap-flow.sh
safety host-safety.sh
safety host-audit.sh
safety host-boundaries.sh
safety host-secrets.sh
safety host-concurrency.sh
modules module-registry.sh
repository scheduler.sh
repository fixture-helpers-test.sh
PLAN
}

# 清单中出现过的分组，按首次出现的顺序。
suite_groups() {
  local group script plan seen=''
  plan="$(suite_plan)" || return 1
  [ -n "$plan" ] || return 1
  while read -r group script; do
    case " $seen " in
      *" $group "*) ;;
      *) seen="${seen:+$seen }$group" ;;
    esac
  done <<< "$plan"
  printf '%s\n' "$seen"
}

# $1 是否为清单中的分组。
suite_known_group() {
  local group plan
  plan="$(suite_plan)" || return 1
  while read -r group _; do
    [ -n "$group" ] && [ "$group" = "$1" ] && return 0
  done <<< "$plan"
  return 1
}

# 按执行顺序输出将运行的“分组 脚本”。$1 为空格分隔的已选分组，空串表示全部；
# $2 非空时只保留以它开头的脚本名。清单只遍历一次，重复的分组不会重复运行。
suite_selection() {
  local selected="${1:-}" prefix="${2:-}" group script plan found=0
  # 进程替换会丢失清单生成器的退出码。先核对清单，避免零项或部分执行误报通过。
  plan="$(suite_plan)" || { echo '无法读取测试清单' >&2; return 1; }
  [ -n "$plan" ] || { echo '测试清单为空' >&2; return 1; }
  while read -r group script; do
    if [ -n "$prefix" ]; then
      case "$script" in "$prefix"*) ;; *) continue ;; esac
    fi
    if [ -n "$selected" ]; then
      case " $selected " in *" $group "*) ;; *) continue ;; esac
    fi
    found=1
    printf '%s %s\n' "$group" "$script" || return 1
  done <<< "$plan"
  [ "$found" -eq 1 ] || { echo '未选中测试脚本' >&2; return 1; }
}

# 当前时间的毫秒数，需要 GNU date。
suite_now() {
  local stamp
  stamp="$(date +%s%3N)" || return 1
  case "$stamp" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$stamp"
}

# 依次在独立进程中执行 suite_selection 的结果，任一脚本失败则返回 1，
# 失败不中断，其余脚本照常执行。$1 为脚本所在目录，$2、$3 同 suite_selection，
# $4 非空时在最后输出耗时统计。
suite_run() {
  local dir="$1" selected="${2:-}" prefix="${3:-}" timings="${4:-}"
  local group script code=0 rc=0 start end elapsed records='' wall
  local -a groups scripts
  local i=0 n rows
  rows="$(suite_selection "$selected" "$prefix")" || return 1
  groups=()
  scripts=()
  # 先读完清单再执行：被测脚本的 stdin 仍是调用者的 stdin。
  while read -r group script; do
    groups+=("$group")
    scripts+=("$script")
  done <<< "$rows"
  n=${#scripts[@]}
  if [ -n "$timings" ]; then wall="$(suite_now)" || return 2; fi
  while [ "$i" -lt "$n" ]; do
    if [ -n "$timings" ] && ! start="$(suite_now)"; then timings=''; fi
    code=0
    bash "$dir/${scripts[$i]}" || code=$?
    [ "$code" -eq 0 ] || rc=1
    if [ -n "$timings" ] && ! end="$(suite_now)"; then timings=''; fi
    if [ -n "$timings" ]; then
      elapsed=$((end - start))
      [ "$elapsed" -ge 0 ] || elapsed=0
      records="${records:+$records$'\n'}${groups[$i]} ${scripts[$i]} $code $elapsed"
    fi
    i=$((i + 1))
  done
  if [ -n "${4:-}" ]; then
    if [ -n "$timings" ] && end="$(suite_now)"; then
      suite_report "$records" "$((end - wall))"
    else
      echo 'run-all: 运行中计时失败，省略统计' >&2
    fi
  fi
  return "$rc"
}

# 输出耗时统计。$1 每行为“分组 脚本 退出码 毫秒”，$2 为整体墙钟毫秒。
suite_report() {
  local records="$1" wall="$2"
  local group script code ms status i=0 g n=0 failed=0 total=0 top=5
  local -a names counts sums
  # 显式置空：set -u 下只声明不赋值的数组不能直接取长度。
  names=()
  counts=()
  sums=()
  printf 'run-all: 耗时统计（分组 脚本 结果 秒）\n'
  while read -r group script code ms; do
    n=$((n + 1))
    total=$((total + ms))
    if [ "$code" -eq 0 ]; then status=PASS; else status=FAIL; failed=$((failed + 1)); fi
    printf '  %-10s %-22s %s %d.%03d\n' "$group" "$script" "$status" $((ms / 1000)) $((ms % 1000))
    # 分组累计按首次执行的顺序排列。
    g=0
    while [ "$g" -lt "${#names[@]}" ] && [ "${names[$g]}" != "$group" ]; do g=$((g + 1)); done
    if [ "$g" -eq "${#names[@]}" ]; then
      names+=("$group")
      counts+=(0)
      sums+=(0)
    fi
    counts[g]=$((counts[g] + 1))
    sums[g]=$((sums[g] + ms))
  done <<< "$records"
  g=0
  while [ "$g" -lt "${#names[@]}" ]; do
    printf '  分组 %-10s %2d 个脚本 %8d.%03d 秒\n' "${names[$g]}" "${counts[$g]}" \
      $((sums[g] / 1000)) $((sums[g] % 1000))
    g=$((g + 1))
  done
  printf '  合计 %d 个脚本：通过 %d，失败 %d；脚本累计 %d.%03d 秒，总耗时 %d.%03d 秒\n' \
    "$n" $((n - failed)) "$failed" $((total / 1000)) $((total % 1000)) $((wall / 1000)) $((wall % 1000))
  # 耗时相同的保持执行顺序。
  [ "$n" -ge "$top" ] || top="$n"
  [ "$top" -gt 0 ] || return 0
  printf '  最慢 %d 项\n' "$top"
  while read -r group script code ms; do
    printf '  %d. %-22s %d.%03d\n' $((i + 1)) "$script" $((ms / 1000)) $((ms % 1000))
    i=$((i + 1))
  done <<< "$(printf '%s\n' "$records" | LC_ALL=C sort -rn -k4,4 -s | head -n "$top")"
}
