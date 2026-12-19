#!/usr/bin/env bash
# 每个命令组使用独立的 Bash 进程和临时目录。测试替身用 $BASH 作 shebang。
# shellcheck disable=SC2034
set -eu

REPO="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
FIX="$REPO/tests/fixtures"
PASS=0
FAIL=0

command -v jq >/dev/null 2>&1 \
  || { printf 'roam tests: 需要 jq（共享 CLI 列表自带；checks 环境由 nativeBuildInputs 提供）\n' >&2; exit 1; }

ok() { PASS=$((PASS + 1)); printf '  ok  %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL %s\n' "$1" >&2; }
expect_eq() { # 描述 got want
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1：got [$2] want [$3]"; fi
}
expect_rc() { # 描述 期望rc 实际rc
  if [ "$3" = "$2" ]; then ok "$1"; else bad "$1：rc=$3 want $2"; fi
}
expect_contains() { # 描述 haystack needle（空格定界——补全/旗标列表用）
  case " $2 " in
    *" $3 "*) ok "$1" ;;
    *) bad "$1：[$2] 不含 [$3]" ;;
  esac
}
expect_sub() { # 描述 haystack needle（无边界子串——路径内匹配用）
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) bad "$1：[$2] 不含 [$3]" ;;
  esac
}

# 加载被测函数；roam.sh 的 set -euo pipefail 会带上，断言逐条显式判 rc，关掉 errexit。
# shellcheck source=/dev/null
. "$REPO/packages/roam.sh"
set +e

WORK="$(mktemp -d)" || exit 1
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK"

finish_tests() {
  printf '%s: %d passed, %d failed\n' "${0##*/}" "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}
