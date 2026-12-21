#!/usr/bin/env bash
# 保留单独执行全部 roam 测试的入口。各组在独立进程中运行。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
rc=0
for group in core generations portability native backup restore uninstall safety prune snapshots history inputs operations modules mnt; do
  bash "$dir/roam-$group.sh" || rc=1
done
exit "$rc"
