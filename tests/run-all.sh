#!/usr/bin/env bash
# tests/ 汇总入口：roam.sh 纯函数单测 + pre-push 门控/快照测试 + 补全 harness +
# 旧名残留检查 + bootstrap 提权与安装流程测试 + 模块注册表一致性门禁。
# 检出内直跑（bash tests/run-all.sh）与 flake checks（ROAM_TEST_REPO 指向 store 副本）
# 行为等价；任一失败即非零退出。
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
RC=0
bash "$DIR/roam-functions.sh" || RC=1
bash "$DIR/prepush-gate.sh" || RC=1
bash "$DIR/prepush-snapshots.sh" || RC=1
bash "$DIR/completion-harness.sh" || RC=1
bash "$DIR/repo-references.sh" || RC=1
bash "$DIR/bootstrap-helpers.sh" || RC=1
bash "$DIR/bootstrap-flow.sh" || RC=1
bash "$DIR/host-safety.sh" || RC=1
bash "$DIR/host-audit.sh" || RC=1
bash "$DIR/host-boundaries.sh" || RC=1
bash "$DIR/host-secrets.sh" || RC=1
bash "$DIR/host-concurrency.sh" || RC=1
bash "$DIR/module-registry.sh" || RC=1
if [ "$RC" -eq 0 ]; then
  printf 'run-all: ALL PASS\n'
else
  printf 'run-all: FAILURES\n' >&2
fi
exit "$RC"
