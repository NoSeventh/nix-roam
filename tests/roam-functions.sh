#!/usr/bin/env bash
# 保留单独执行全部 roam 测试的入口：清单同 tests/suite.sh，只运行其中的 roam-*.sh。
# 各组在独立进程中运行。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$dir/suite.sh"
rc=0
suite_run "$dir" '' roam- || rc=1
exit "$rc"
