#!/usr/bin/env bash
# tests/ 汇总入口：按 tests/suite.sh 的固定清单依次执行全部离线回归测试，即
# roam 命令各组、pre-push 门控与快照、补全、仓库引用、引导和宿主安全测试。
# 检出内直跑（bash tests/run-all.sh）与 flake checks（ROAM_TEST_REPO 指向 store 副本）
# 行为等价；任一失败即非零退出。--group、--timings、--list 与 --help 见 usage。
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$DIR/suite.sh"

usage() {
  local groups='' group
  cat <<'USAGE'
用法：bash tests/run-all.sh [--group 分组]... [--timings] [--list] [--help]

无参数时按固定顺序执行全部离线回归测试，每个脚本在独立 Bash 进程中运行。
任一脚本失败后仍继续执行其余脚本，最后输出汇总并以 1 退出。

  --group 分组  只执行该分组，可重复指定；重复的分组只运行一次
  --timings     结束后输出每个脚本的耗时与结果、各分组累计、总耗时和最慢的 5 项
  --list        只按执行顺序列出“分组 脚本”，不运行测试
  --help        显示本说明

USAGE
  while read -r group; do
    groups="${groups:+$groups }$group"
  done < <(suite_groups)
  printf '分组：%s。各分组所含脚本见 --list，加 --group 只列出一个分组。\n' "$groups"
}

die() {
  printf 'run-all: %s\n' "$1" >&2
  printf '运行 bash tests/run-all.sh --help 查看用法\n' >&2
  exit 2
}

selected='' # 空格分隔的已选分组，空串表示全部
timings=''
action=run
while [ "$#" -gt 0 ]; do
  case "$1" in
    --group)
      [ "$#" -ge 2 ] || die "$1 缺少分组名"
      suite_known_group "$2" || die "未知分组：$2"
      # 重复的分组无需去重：suite_selection 只遍历一次清单。
      selected="${selected:+$selected }$2"
      shift 2
      ;;
    --timings) timings=1; shift ;;
    --list) action=list; shift ;;
    --help) action=help; shift ;;
    *) die "未知参数：$1" ;;
  esac
done

case "$action" in
  help)
    usage
    exit 0
    ;;
  list)
    suite_selection "$selected" ''
    exit 0
    ;;
esac
if [ -n "$timings" ]; then
  case "$(suite_now)" in '' | *[!0-9]*) die "无法取得毫秒时间，--timings 需要 GNU date" ;; esac
fi
RC=0
suite_run "$DIR" "$selected" '' "$timings" || RC=1
if [ "$RC" -eq 0 ]; then
  printf 'run-all: ALL PASS\n'
else
  printf 'run-all: FAILURES\n' >&2
fi
exit "$RC"
