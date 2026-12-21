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

printf 'completion-harness: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
