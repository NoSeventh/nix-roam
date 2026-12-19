#!/usr/bin/env bash
# Shell 函数替身通过被测命令间接调用，子 shell 中的环境修改仅在该用例内有效。
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1

# --- meta_username（meta.json 提取，解析失败须中止而非回落）---
out="$(cd "$FIX/meta-good" && meta_username)"; rc=$?
expect_rc 'meta_username：合法 meta.json rc=0' 0 "$rc"
expect_eq 'meta_username：取值' "$out" tester
out="$(cd "$FIX/meta-bad" && meta_username 2>/dev/null)"; rc=$?
expect_rc 'meta_username：缺 username 字段须拒绝' 1 "$rc"
out="$(cd "$REPO" && meta_username)"; rc=$?
expect_rc 'meta_username：仓库真实 meta.json rc=0' 0 "$rc"
expect_eq 'meta_username：仓库 username 非空' "$( [ -n "$out" ] && printf yes )" yes

# --- standalone_target（uname 打桩：kernel 在 source 期捕获，须在桩内重 source）---
stub_target() { # $1=uname -s $2=uname -m
  (
    STUB_S="$1"
    STUB_M="$2"
    uname() {
      case "$1" in
        -s) printf '%s\n' "$STUB_S" ;;
        -m) printf '%s\n' "$STUB_M" ;;
        *) printf 'stub\n' ;;
      esac
    }
    # shellcheck source=/dev/null
    . "$REPO/packages/roam.sh"
    standalone_target
  )
}
out="$(stub_target Linux x86_64)"; rc=$?
expect_rc 'standalone_target：Linux/x86_64 rc=0' 0 "$rc"
expect_eq 'standalone_target：Linux/x86_64' "$out" x86_64-linux
out="$(stub_target Linux aarch64)"; rc=$?
expect_rc 'standalone_target：Linux/aarch64 rc=0' 0 "$rc"
expect_eq 'standalone_target：Linux/aarch64' "$out" aarch64-linux
out="$(stub_target Linux arm64)"; rc=$?
expect_eq 'standalone_target：Linux/arm64 别名' "$out" aarch64-linux
out="$(stub_target Darwin arm64 2>/dev/null)"; rc=$?
expect_rc 'standalone_target：拒绝 Darwin/arm64' 1 "$rc"
out="$(stub_target Darwin x86_64 2>/dev/null)"; rc=$?
expect_rc 'standalone_target：Intel Mac 须拒绝' 1 "$rc"
out="$(stub_target Linux riscv64 2>/dev/null)"; rc=$?
expect_rc 'standalone_target：未支持架构须拒绝' 1 "$rc"
out="$(stub_target SunOS x86_64 2>/dev/null)"; rc=$?
expect_rc 'standalone_target：未支持系统须拒绝' 1 "$rc"

for label in '"Test Linux"' "'Test Linux'" 'Test Linux'; do
  printf 'PRETTY_NAME=%s\n' "$label" >"$WORK/os-release"
  expect_eq 'os-release：单双引号及无引号均可读' "$(os_pretty_name "$WORK/os-release")" 'Test Linux'
done
: >"$WORK/os-release"
expect_eq 'os-release：字段缺失时允许回落内核名称' "$(os_pretty_name "$WORK/os-release")" ''
expect_eq 'os-release：文件缺失时允许回落' "$(os_pretty_name "$WORK/missing")" ''

finish_tests
