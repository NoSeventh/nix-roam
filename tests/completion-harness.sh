#!/usr/bin/env bash
# roam 补全 harness —— 模拟 COMP_WORDS/COMP_CWORD 直调 _roam（与实机 TAB 同一代码路径）。
# 断言只取宿主无关子集：rollback 的世代号依赖实机 profile 状态（本机/CI 沙箱各异），
# 只断言旗标存在性；update 的输入名读当前检出 flake.lock（真实数据），只做成员断言。
# 运行：检出内 bash tests/completion-harness.sh；或经 flake checks（ROAM_TEST_REPO）。
set -u

REPO="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); printf '  ok  %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL %s\n' "$1" >&2; }
expect_eq() { # 描述 got want
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1：got [$2] want [$3]"; fi
}
expect_contains() { # 描述 haystack needle
  case " $2 " in
    *" $3 "*) ok "$1" ;;
    *) bad "$1：[$2] 不含 [$3]" ;;
  esac
}

# shellcheck source=/dev/null
. "$REPO/packages/roam-completion.bash"

# 以参数构造 COMP_WORDS（末位=当前词），返回补全项（每行一个）
compline() {
  COMP_WORDS=("$@")
  COMP_CWORD=$(( ${#COMP_WORDS[@]} - 1 ))
  COMPREPLY=()
  _roam
  if [ "${#COMPREPLY[@]}" -gt 0 ]; then
    printf '%s\n' "${COMPREPLY[@]}"
  fi
}

# 便于整表比较：多行输出并成单行（空格分隔）
joined() { local s; s="$(tr '\n' ' ')"; printf '%s' "${s% }"; }

# update 分支读 cwd 的 flake.lock —— 在仓库根跑（store 副本与检出同样可读）
cd "$REPO" || exit 9

# --- 一级 ---
got="$(compline roam '' | joined)"
expect_eq '一级：十七子命令 + help' "$got" 'switch status doctor backup restore uninstall rollback gc prune size check update flake module mnt native info help -h --help'
got="$(compline roam ch | joined)"
expect_eq '前缀 ch → check' "$got" 'check'
got="$(compline roam fl | joined)"
expect_eq '前缀 fl → flake' "$got" 'flake'
got="$(compline roam - | joined)"
expect_eq '前缀 - → 帮助旗标' "$got" '-h --help'

# --- check：旗标 + 两个目标 + 旗标后补目标 ---
got="$(compline roam check '' | joined)"
expect_eq 'check：旗标 + 两个目标' "$got" '--build x86_64-linux aarch64-linux'
got="$(compline roam prune --l | joined)"
expect_eq "prune 日志与统计" "$got" "--list --logs"
got="$(compline roam prune --sn | joined)"
expect_eq "prune 快照" "$got" "--snapshots"
got="$(compline roam prune --tr | joined)"
expect_eq "prune 恢复记录" "$got" "--transactions"
got="$(compline roam prune --mi | joined)"
expect_eq "prune 迁移备份" "$got" "--migrations"
got="$(compline roam prune --older-than "" | joined)"
expect_eq "prune 保留时间" "$got" "30d 60d 90d 180d 365d"
got="$(compline roam doctor --s | joined)"
expect_eq "doctor 安全检查补全" "$got" "--safety"
got="$(compline roam doctor --o | joined)"
expect_eq "doctor 离线补全" "$got" "--offline"
got="$(compline roam uninstall --res | joined)"
expect_eq "uninstall 中断续做" "$got" "--resume"
got="$(compline roam restore --res | joined)"
expect_eq "restore 中断续做" "$got" "--resume"
got="$(compline roam backup --a | joined)"
expect_eq "backup 接管补全" "$got" "--adopt"
got="$(compline roam doctor --p | joined)"
expect_eq "doctor 路径补全" "$got" "--path"

got="$(compline roam check --b | joined)"
expect_eq 'check：--b → --build' "$got" '--build'
got="$(compline roam check ws | joined)"
expect_eq 'check：不补旧系统目标' "$got" ''
got="$(compline roam check a | joined)"
expect_eq 'check：a → ARM Linux' "$got" 'aarch64-linux'
got="$(compline roam check --build '' | joined)"
expect_eq 'check：旗标后仍补目标' "$got" '--build x86_64-linux aarch64-linux'

# --- update：旗标 + 实时输入名（flake.lock 真实数据，成员断言）---
got="$(compline roam update '' | joined)"
case "$got" in
  '-a --all' | '-a --all '*) ok 'update：旗标前缀' ;;
  *) bad "update：旗标前缀 got [$got]" ;;
esac
expect_contains 'update：补出 nixpkgs 输入名' "$got" nixpkgs
expect_contains 'update：补出 nixvim 输入名' "$got" nixvim

# --- flake：旗标 ---
got="$(compline roam flake '' | joined)"
expect_eq 'flake：旗标' "$got" '-a --all'
got="$(compline roam flake --a | joined)"
expect_eq 'flake：--a → --all' "$got" '--all'

# --- rollback：世代号宿主相关，只断言旗标 ---
got="$(compline roam rollback '' | joined)"
expect_contains 'rollback：--list' "$got" --list
expect_contains 'rollback：-y' "$got" -y
expect_contains 'rollback：--yes' "$got" --yes

# --- module：子动作两级 + 模块名（自 registry.json 实时提取，仓库根跑）---
got="$(compline roam module '' | joined)"
expect_eq 'module：子动作' "$got" 'init list migrate enable disable --help'
got="$(compline roam module in | joined)"
expect_eq 'module：前缀 in → init' "$got" 'init'
got="$(compline roam module list '' | joined)"
expect_eq 'module：list 后只补 --host' "$got" '--host'
got="$(compline roam module enable '' | joined)"
expect_contains 'module：enable 补 --host' "$got" '--host'
expect_contains 'module：enable 补真实模块名 terminals' "$got" 'terminals'
expect_contains 'module：enable 补真实模块名 media' "$got" 'media'
got="$(compline roam module enable zz | joined)"
expect_eq 'module：enable 前缀 zz 无匹配为空' "$got" ''
got="$(compline roam module disable and | joined)"
expect_eq 'module：disable 前缀 and → android' "$got" 'android'

got="$(compline roam module list --host '' | joined)"
expect_eq 'module：--host 只补 Linux 架构' "$got" 'x86_64-linux aarch64-linux'

got="$(compline roam module migrate '' | joined)"
expect_eq 'module：迁移选项' "$got" '--dry-run --keep-selection --host'
got="$(compline roam size '' | joined)"
expect_eq 'size：大文件列表' "$got" '--top'
# --- mnt ---
got="$(compline roam mnt '' | joined)"
expect_eq 'mnt：动作' "$got" 'start stop status --help'
got="$(compline roam mnt sta | joined)"
expect_eq 'mnt：sta 前缀' "$got" 'start status'
got="$(compline roam mnt start '' | joined)"
expect_eq 'mnt：动作后无额外参数' "$got" ''

# --- gc：四旗标与 --older-than 取值 ---
got="$(compline roam gc '' | joined)"
expect_eq 'gc：四旗标' "$got" '--dry-run --all --system --older-than'
got="$(compline roam gc --older-than '' | joined)"
expect_eq 'gc：--older-than 取值' "$got" '7d 14d 30d'

# --- 无自有补全 / 未知子命令 ---
got="$(compline roam switch '')"
expect_eq 'switch：空补全' "$got" ''
got="$(compline roam status '')"
expect_eq 'status：空补全' "$got" ''
got="$(compline roam bogus '')"
expect_eq '未知子命令：空补全' "$got" ''

# --- 帮助入口无副作用 & 一级命令四处一致性 ---
# shellcheck source=/dev/null
source "$REPO/tests/fixture-helpers.sh" || exit 1
# shellcheck source=/dev/null
source "$REPO/tests/file-audit.sh" || exit 1
help_work="$(mktemp -d)" || exit 1
trap 'rm -rf "$help_work"' EXIT
unset ROAM_LIB_DIR
export HOME="$help_work/home" XDG_STATE_HOME="$help_work/home/state"
mkdir -p "$HOME/cwd" "$help_work/tools" || exit 1
fixture_stub_forbidden "$help_work/tools" "$help_work/forbidden" 91 \
  nix nix-env nix-collect-garbage home-manager git sudo ssh sshfs nh curl mountpoint findmnt || exit 1
audit_begin "$help_work" || exit 1
run_help() {
  (
    cd "$HOME/cwd" || exit 1
    PATH="$help_work/tools:$PATH" bash "$REPO/packages/roam.sh" "$@" </dev/null
  )
}
run_help --help >"$help_work/help" 2>"$help_work/stderr"
help_rc=$?
expect_eq '帮助：--help rc=0' "$help_rc" 0
audit_end --help || exit 1
for variant in '' help -h; do
  if [ -n "$variant" ]; then
    run_help "$variant" > "$help_work/out" 2>>"$help_work/stderr"
  else
    run_help > "$help_work/out" 2>>"$help_work/stderr"
  fi
  v_rc=$?
  expect_eq "帮助：${variant:-无参数} rc=0" "$v_rc" 0
  audit_end "${variant:-no-args}" || exit 1
  if cmp "$help_work/out" "$help_work/help"; then
    ok "帮助：${variant:-无参数} 输出与 --help 一致"
  else
    bad "帮助：${variant:-无参数} 输出与 --help 不一致"
  fi
done
expect_eq '帮助：stderr 为空' "$(test ! -s "$help_work/stderr" && echo clean || echo dirty)" clean
expect_eq '帮助：不创建状态目录与日志' "$(test ! -e "$XDG_STATE_HOME" && echo clean || echo dirty)" clean
expect_eq '帮助：不调用外部维护命令' "$(test ! -e "$help_work/forbidden" && echo clean || echo dirty)" clean

unk_out="$(run_help __unknown_cmd__ 2>&1 >"$help_work/out")"
unk_rc=$?
expect_eq '未知命令：非零退出 rc=1' "$unk_rc" 1
expect_eq '未知命令：stdout 为空' "$(test ! -s "$help_work/out" && echo clean || echo dirty)" clean
case "$unk_out" in
  *'用法：roam'*) ok '未知命令：stderr 输出用法提示' ;;
  *) bad "未知命令：stderr 输出用法提示：[$unk_out] 不含 [用法：roam]" ;;
esac
expect_eq '未知命令：不创建状态目录' "$(test ! -e "$XDG_STATE_HOME" && echo clean || echo dirty)" clean
expect_eq '未知命令：不调用外部维护命令' "$(test ! -e "$help_work/forbidden" && echo clean || echo dirty)" clean
audit_end unknown || exit 1

dispatched="$(awk '
  /case "\$cmd" in/ { in_case=1; next }
  in_case && /^[[:space:]]*esac([[:space:]]|$)/ { in_case=0; next }
  in_case && /\)/ {
    line=$0
    sub(/\).*/, "", line)
    gsub(/[[:space:]]+/, "", line)
    n=split(line, parts, "|")
    for (i=1; i<=n; i++) {
      p=parts[i]
      if (p != "" && p != "*" && p != "help" && p != "-h" && p != "--help") print p
    }
  }
' "$REPO/packages/roam.sh" | LC_ALL=C sort -u)"
expect_eq '一致性：分发的一级命令为 17 个' "$(printf '%s\n' "$dispatched" | wc -l | tr -d ' ')" 17
help_cmds="$(awk '/^  [a-z][a-z0-9-]*/ { if ($1 != "help") print $1 }' "$help_work/help" | LC_ALL=C sort -u)"
expect_eq '一致性：help 输出覆盖全部一级命令' "$help_cmds" "$dispatched"
comp_raw="$(compline roam '' | joined)"
comp_cmds="$(compline roam '' | awk '$1 != "help" && $1 != "-h" && $1 != "--help"' | LC_ALL=C sort -u)"
expect_eq '一致性：一级补全覆盖全部一级命令' "$comp_cmds" "$dispatched"
for flag in help -h --help; do
  expect_contains "一致性：一级补全含 $flag" "$comp_raw" "$flag"
done
missing_docs=''
while IFS= read -r cmd; do
  if ! grep -qE "(roam ${cmd}([^a-z0-9_-]|$)|\`${cmd}\`)" "$REPO/docs/roam.md"; then
    missing_docs="${missing_docs:+$missing_docs }$cmd"
  fi
done <<< "$dispatched"
expect_eq '一致性：docs/roam.md 覆盖全部一级命令' "$missing_docs" ''

printf 'completion-harness: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
