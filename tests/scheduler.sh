#!/usr/bin/env bash
# 回归测试入口自身的调度：把 run-all.sh、suite.sh 和 roam-functions.sh 复制到临时
# 目录，用只记录名字的替身代替真实测试脚本。预期清单在本文件独立写死，不从
# tests/suite.sh 读取，避免自我验证。
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "scheduler: failed at line $LINENO" >&2' ERR

# 默认完整运行的顺序：每行“分组 脚本”。
expected_plan=$(cat <<'EOF'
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
EOF
)
# tests/ 中不由 run-all.sh 调度的脚本：供 source 的库、独立集成入口和入口自身。
other_scripts=$(cat <<'EOF'
doctor-safety-bench.sh
file-audit.sh
fixture-helpers.sh
helpers.sh
lifecycle-cases.sh
lifecycle.sh
linux-matrix.sh
profile-tools.sh
run-all.sh
roam-functions.sh
suite.sh
terminal-configs.sh
EOF
)

count=0
fail() {
  printf 'scheduler: %s\n' "$1" >&2
  shift
  [ "$#" -eq 0 ] || printf '%s\n' "$@" >&2
  exit 1
}
# 描述 实际 期望
same() {
  if [ "$2" != "$3" ]; then
    fail "$1" '--- 实际 ---' "$2" '--- 期望 ---' "$3"
  fi
  count=$((count + 1))
}
# 描述 命令...
check() {
  local what="$1"
  shift
  "$@" || fail "$what"
  count=$((count + 1))
}
# $1 是否含 $2
has() {
  case "$1" in *"$2"*) return 0 ;; esac
  return 1
}
# 按默认顺序输出所给分组的“分组 脚本”行。
plan_of() {
  local group script wanted=" $* "
  while read -r group script; do
    case "$wanted" in
      *" $group "*) printf '%s %s\n' "$group" "$script" ;;
    esac
  done <<< "$expected_plan"
}
names() { plan_of "$@" | cut -d' ' -f2; }
all_names="$(names core lifecycle safety modules repository bootstrap)"

store="$work/store"
mkdir -p "$store/tests" "$work/bin" "$work/tmp" "$work/elsewhere"
for file in run-all.sh suite.sh roam-functions.sh; do
  cp "$repo/tests/$file" "$store/tests/$file"
done
# 替身只记录脚本名和继承到的 ROAM_TEST_REPO，并按环境变量决定失败或休眠。
while read -r group script; do
  {
    printf '#!%s\n' "$BASH"
    cat <<'STUB'
name="${0##*/}"
printf '%s\n' "$name" >> "$SCHED_LOG"
printf '%s\n' "${ROAM_TEST_REPO:-}" >> "$SCHED_REPO"
case " ${SCHED_FAIL:-} " in *" $name "*) exit 1 ;; esac
read -r -a items <<< "${SCHED_SLEEP:-}"
for item in "${items[@]}"; do
  case "$item" in "$name="*) sleep "${item#*=}" ;; esac
done
STUB
  } > "$store/tests/$script"
  chmod +x "$store/tests/$script"
done <<< "$expected_plan"

entry="$store/tests/run-all.sh"
log="$work/executed"
seen="$work/seen"
fail_with=''
slow=''
# 从仓库外的目录以绝对路径运行复制后的入口，结果写入 rc、out。
run_entry() { # $1 入口，其余为参数
  local run="$1"
  shift
  : > "$log"
  : > "$seen"
  rc=0
  out="$(cd "$work/elsewhere" && SCHED_LOG="$log" SCHED_REPO="$seen" SCHED_FAIL="$fail_with" \
    SCHED_SLEEP="$slow" TMPDIR="$work/tmp" bash "$run" "$@" </dev/null 2>&1)" || rc=$?
}
executed() { cat "$log"; }
last_line() { printf '%s\n' "$out" | tail -n 1; }
# 耗时表中各脚本的“脚本 结果”，保持执行顺序。
results() { printf '%s\n' "$out" | awk 'NF == 4 && ($3 == "PASS" || $3 == "FAIL") {print $2, $3}'; }
# 最慢列表中的脚本名，保持列出顺序。
slowest() { printf '%s\n' "$out" | awk '$1 ~ /^[0-9]+\.$/ {print $2}'; }

# 默认完整运行：清单中的脚本各执行一次，顺序不变。
same '预期清单自身没有重复' "$(printf '%s\n' "$all_names" | LC_ALL=C sort | uniq -d)" ''
run_entry "$entry"
check '默认运行成功' [ "$rc" -eq 0 ]
same '默认运行按固定顺序执行全部脚本' "$(executed)" "$all_names"
same '默认运行没有重复执行' "$(executed | LC_ALL=C sort | uniq -d)" ''
same '默认运行的汇总标记' "$(last_line)" 'run-all: ALL PASS'
# ROAM_TEST_REPO 原样传给被测脚本：flake check 会设置它，本地直跑则没有。
same '被测脚本原样继承调用者的 ROAM_TEST_REPO' "$(LC_ALL=C sort -u "$seen")" "${ROAM_TEST_REPO:-}"

# --help 与 --list 只读。
run_entry "$entry" --list
check '--list 成功' [ "$rc" -eq 0 ]
same '--list 按执行顺序列出完整清单' "$out" "$expected_plan"
check '--list 不运行测试' [ ! -s "$log" ]
check '--list 不生成临时文件' [ -z "$(ls -A "$work/tmp")" ]
run_entry "$entry" --list --group modules --group bootstrap
same '--list 配合 --group 只列出所选分组' "$out" "$(plan_of modules bootstrap)"
run_entry "$entry" --help
check '--help 成功' [ "$rc" -eq 0 ]
check '--help 不运行测试' [ ! -s "$log" ]
check '--help 不生成临时文件' [ -z "$(ls -A "$work/tmp")" ]
for word in --group --timings --list core lifecycle safety modules repository bootstrap; do
  check "--help 说明 $word" has "$out" "$word"
done
out="$(cd "$store" && CDPATH=.:.. bash tests/run-all.sh --list 2>&1)" || fail 'CDPATH 干扰入口路径'
same 'CDPATH 不改变相对入口的清单' "$out" "$expected_plan"

# 单个分组只执行本组脚本，顺序仍按清单。
for group in core lifecycle safety modules repository bootstrap; do
  run_entry "$entry" --group "$group"
  check "--group $group 成功" [ "$rc" -eq 0 ]
  same "--group $group 只执行本组脚本" "$(executed)" "$(names "$group")"
  same "--group $group 的汇总标记" "$(last_line)" 'run-all: ALL PASS'
done

# 多分组按清单顺序合并，重复分组只运行一次。
run_entry "$entry" --group lifecycle --group safety
check '多分组运行成功' [ "$rc" -eq 0 ]
same '多分组合并执行' "$(executed)" "$(names lifecycle safety)"
run_entry "$entry" --group safety --group lifecycle
same '分组参数顺序不改变执行顺序' "$(executed)" "$(names lifecycle safety)"
run_entry "$entry" --group core --group core --group modules
same '重复分组只运行一次' "$(executed)" "$(names core modules)"

# 未知分组、缺少参数和未知选项：非零退出，且不运行任何测试。
for args in '--group bogus' '--group' '--bogus' 'extra' '--list extra' '--group core --group nope'; do
  # shellcheck disable=SC2086  # 每组参数刻意按空白拆分。
  run_entry "$entry" $args
  check "[$args] 非零退出" [ "$rc" -ne 0 ]
  check "[$args] 不运行测试" [ ! -s "$log" ]
done
run_entry "$entry" --group bogus
check '未知分组的报错点名该分组' has "$out" 'bogus'
run_entry "$entry" --group
check '缺少分组名的报错点名该选项' has "$out" '--group'

# 单个脚本失败后其余脚本继续执行。
fail_with=roam-prune.sh
run_entry "$entry"
check '单个脚本失败时非零退出' [ "$rc" -ne 0 ]
same '失败后其余脚本仍全部执行' "$(executed)" "$all_names"
same '失败后的汇总标记' "$(last_line)" 'run-all: FAILURES'

# 多个脚本失败时同样继续，并在耗时表中逐项标记。
fail_with='roam-core.sh host-secrets.sh'
run_entry "$entry"
check '多个脚本失败时非零退出' [ "$rc" -ne 0 ]
same '多个失败后其余脚本仍全部执行' "$(executed)" "$all_names"
same '多个失败后的汇总标记' "$(last_line)" 'run-all: FAILURES'
# Bash 3.2 无法解析双引号内命令替换里的 case 模式，经由函数生成预期结果。
expected_results() {
  local name
  while read -r name; do
    case " $fail_with " in
      *" $name "*) printf '%s FAIL\n' "$name" ;;
      *) printf '%s PASS\n' "$name" ;;
    esac
  done <<< "$all_names"
}
want="$(expected_results)"
run_entry "$entry" --timings
same '耗时表逐项标记通过和失败' "$(results)" "$want"
check '失败时耗时统计不改变退出码' [ "$rc" -ne 0 ]
same '失败时耗时统计不改变汇总标记' "$(last_line)" 'run-all: FAILURES'
fail_with=''

# --timings 不改变执行集合和退出码。
run_entry "$entry" --timings
check '带耗时统计时成功' [ "$rc" -eq 0 ]
same '--timings 执行集合不变' "$(executed)" "$all_names"
same '耗时表覆盖全部脚本且顺序不变' "$(results)" "$(printf '%s\n' "$all_names" | sed 's/$/ PASS/')"
check '耗时表恰好列出最慢的 5 项' [ "$(slowest | wc -l)" -eq 5 ]
for group in core lifecycle safety modules repository bootstrap; do
  check "耗时统计包含分组 $group 的累计" has "$out" "分组 $group "
done
check '耗时统计包含总耗时' has "$out" '总耗时'
same '--timings 后的汇总标记仍是最后一行' "$(last_line)" 'run-all: ALL PASS'
# 脚本不足五个时，最慢列表只列出现有的脚本。耗时接近，不比较先后。
run_entry "$entry" --group bootstrap --timings
check '不足五个脚本时运行成功' [ "$rc" -eq 0 ]
same '不足五个脚本时最慢列表只列现有脚本' "$(slowest | LC_ALL=C sort)" "$(names bootstrap | LC_ALL=C sort)"
check '不足五个脚本时标题写明实际项数' has "$out" '最慢 2 项'

# 排序和累计使用确定的时间差，避免负载波动改变名次。第 5、6 项同耗时。
printf '#!%s\n' "$BASH" > "$work/bin/date"
cat >> "$work/bin/date" <<'CLOCK'
awk '
  $1=="module-registry.sh" {ms+=360}
  $1=="roam-modules.sh" {ms+=300}
  $1=="bootstrap-flow.sh" {ms+=240}
  $1=="bootstrap-helpers.sh" {ms+=180}
  $1=="roam-native.sh" || $1=="roam-mnt.sh" {ms+=120}
  END {print 1000000+ms}' "$SCHED_LOG"
CLOCK
chmod +x "$work/bin/date"
PATH="$work/bin:$PATH" run_entry "$entry" --group modules --group bootstrap --group core --timings
check '最慢列表所在的运行成功' [ "$rc" -eq 0 ]
same '最慢列表为耗时最长的五项，按降序' "$(slowest)" 'module-registry.sh
roam-modules.sh
bootstrap-flow.sh
bootstrap-helpers.sh
roam-native.sh'
check '计时合计及墙钟时间准确' has "$out" '脚本累计 1.320 秒，总耗时 1.320 秒'
same '分组累计准确' "$(awk '$1=="分组" {print $2,$5}' <<< "$out")" 'core 0.240
modules 0.660
bootstrap 0.420'
# 休眠 0.36 秒的替身实测不得少于 0.30 秒：耗时来自真实测量而非占位值。
slow="module-registry.sh=0.36"
run_entry "$entry" --group modules --timings
# shellcheck disable=SC2016  # awk 字段，不是 shell 变量。
check '耗时反映真实执行时间' awk '$1 == "1." { found = 1; ok = ($3 >= 0.30) } END { exit !(found && ok) }' <<< "$out"
slow=''

# 仓库外以绝对路径启动真实入口。
out="$(cd "$work/elsewhere" && bash "$repo/tests/run-all.sh" --list </dev/null 2>&1)" || fail '真实入口 --list 失败'
same '真实入口在仓库外按绝对路径列出同一清单' "$out" "$expected_plan"

# roam-functions.sh 兼容入口执行全部 roam-*.sh。
roam_names="$(grep '^roam-' <<< "$all_names")"
run_entry "$store/tests/roam-functions.sh"
check '兼容入口成功' [ "$rc" -eq 0 ]
same '兼容入口按原顺序执行全部 roam 测试' "$(executed)" "$roam_names"
fail_with=roam-core.sh
run_entry "$store/tests/roam-functions.sh"
check '兼容入口在失败时非零退出' [ "$rc" -ne 0 ]
same '兼容入口失败后仍执行其余 roam 测试' "$(executed)" "$roam_names"
fail_with=''

# 模拟 flake check：ROAM_TEST_REPO 指向 store 副本，入口按自身所在目录找脚本。
: > "$log"
: > "$seen"
rc=0
out="$(cd "$work/elsewhere" && ROAM_TEST_REPO="$store" SCHED_LOG="$log" SCHED_REPO="$seen" \
  bash "$entry" --group modules </dev/null 2>&1)" || rc=$?
check 'ROAM_TEST_REPO 环境下运行成功' [ "$rc" -eq 0 ]
same 'ROAM_TEST_REPO 环境下从入口所在目录执行脚本' "$(executed)" "$(names modules)"
same '被测脚本原样继承 ROAM_TEST_REPO' "$(LC_ALL=C sort -u "$seen")" "$store"
check '每个被执行的脚本都继承了它' [ "$(wc -l < "$seen")" -eq 2 ]

# 无法取得毫秒时间时，--timings 在运行任何测试前明确失败。
printf '#!%s\necho 1700000000N\n' "$BASH" > "$work/bin/date"
chmod +x "$work/bin/date"
: > "$log"
rc=0
out="$(cd "$work/elsewhere" && PATH="$work/bin:$PATH" SCHED_LOG="$log" SCHED_REPO="$seen" \
  bash "$entry" --timings </dev/null 2>&1)" || rc=$?
check '无法计时时按用法错误退出' [ "$rc" -eq 2 ]
check '无法计时不运行测试' [ ! -s "$log" ]

# 统计中途失效时，仍须运行剩余脚本并保留真实失败。
# shellcheck disable=SC2016  # SCHED_LOG 在替身中展开。
printf '#!%s\n[ ! -s "$SCHED_LOG" ] || exit 1\necho 1000000\n' "$BASH" > "$work/bin/date"
fail_with=roam-modules.sh
PATH="$work/bin:$PATH" run_entry "$entry" --group modules --timings
same '中途计时失败仍完整执行' "$(executed)" "$(names modules)"
same '中途计时失败不掩盖脚本失败' "$rc" 1
check '不输出失真的耗时' has "$out" '省略统计'
fail_with=''

# 只修改复制到临时目录的清单。读到一半失败时禁止执行残缺的计划。
chmod u+w "$store/tests/suite.sh"
printf '\nsuite_plan() { echo "core roam-core.sh"; return 77; }\n' >> "$store/tests/suite.sh"
for run in "$entry" "$store/tests/roam-functions.sh"; do
  run_entry "$run"
  check '清单读取失败不能误报通过' [ "$rc" -ne 0 ]
  check '不运行残缺清单' [ ! -s "$log" ]
done
run_entry "$entry" --list
check '列举失败返回非零' [ "$rc" -ne 0 ]
printf '\nsuite_plan() { return 0; }\n' >> "$store/tests/suite.sh"
run_entry "$entry"
check '空清单不能误报通过' [ "$rc" -ne 0 ]

# 清单完整性：只比对、不执行。tests/*.sh 必须在清单里，或是已知的不经调度的脚本。
present="$(find "$repo/tests" -maxdepth 1 -name '*.sh' -printf '%f\n' | LC_ALL=C sort)"
listed="$(printf '%s\n%s\n' "$all_names" "$other_scripts" | LC_ALL=C sort)"
same '每个测试脚本都已登记或属于已知的不经调度脚本' \
  "$(LC_ALL=C comm -3 <(printf '%s\n' "$present") <(printf '%s\n' "$listed"))" ''

echo "scheduler: $count passed, 0 failed"
