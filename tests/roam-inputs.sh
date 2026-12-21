#!/usr/bin/env bash
# Shell 函数替身通过被测命令间接调用，子 shell 中的环境修改仅在该用例内有效。
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1

# --- choose_inputs（fixture flake.lock + stdin 打桩；菜单走 stderr 丢弃）---
choose() { # $1=模拟输入行；stdout=选定输入名（空=全部），rc 透传
  (
    cd "$FIX" || exit 9
    printf '%s\n' "$1" | choose_inputs 2>/dev/null
  )
}
sel="$(choose '' )"; rc=$?
expect_rc 'choose_inputs：回车 rc=0' 0 "$rc"
expect_eq 'choose_inputs：回车 → 空（=全部）' "$sel" ''
sel="$(choose '2')"; rc=$?
expect_rc 'choose_inputs：编号选择 rc=0' 0 "$rc"
expect_eq 'choose_inputs：编号 2 → 第二个输入名' "$sel" nixpkgs-stable
sel="$(choose '1 3')"; rc=$?
expect_eq 'choose_inputs：多编号空格分隔' "$sel" 'nixpkgs home-manager'
sel="$(choose 'nixpkgs, nixvim')"; rc=$?
expect_eq 'choose_inputs：名称逗号混用' "$sel" 'nixpkgs nixvim'
sel="$(choose '4, 1')"; rc=$?
expect_eq 'choose_inputs：编号逗号混用（输出按输入顺序）' "$sel" 'nixvim nixpkgs'
sel="$(choose '9' 2>/dev/null)"; rc=$?
expect_rc 'choose_inputs：越界编号须拒绝' 1 "$rc"
sel="$(choose 'bogus' 2>/dev/null)"; rc=$?
expect_rc 'choose_inputs：未知输入名须拒绝' 1 "$rc"

# --- read_flake_lock / lock_date / cmd_flake（fixture + 仓库真实 flake.lock）---
out="$(
  cd "$FIX" || exit 9
  if read_flake_lock; then printf 'rc0\n'; else printf 'rc1\n'; fi
  printf 'roots=%s\n' "${ROOT_KEYS[*]}"
  printf 'nodes=%s\n' "${LOCK_NAMES[*]}"
  printf 'revs=%s\n' "${LOCK_REVS[*]}"
  printf 'epochs=%s\n' "${LOCK_EPOCHS[*]}"
  printf 'nrefs=%s\n' "${#LOCK_REFS[@]}"
)"
expect_eq 'read_flake_lock：fixture 全字段解析' "$out" 'rc0
roots=nixpkgs nixpkgs-stable home-manager nixvim
nodes=nixpkgs nixpkgs-stable home-manager nixvim
revs=1111111111111111111111111111111111111111 2222222222222222222222222222222222222222 3333333333333333333333333333333333333333 4444444444444444444444444444444444444444
epochs=1750000000 1750000001 1750000002 1750000003
nrefs=4'
out="$(
  cd "$REPO" || exit 9
  if read_flake_lock; then printf 'rc0\n'; else printf 'rc1\n'; fi
  printf 'roots=%s\n' "${ROOT_KEYS[*]}"
  printf 'nodes=%s\n' "${#LOCK_NAMES[@]}"
  printf 'rev40=%s/%s\n' "$(printf '%s\n' "${LOCK_REVS[@]}" | grep -c '^[0-9a-f]\{40\}$' || true)" "${#LOCK_NAMES[@]}"
  j=0
  while [ "$j" -lt "${#ROOT_KEYS[@]}" ]; do
    [ "${ROOT_KEYS[$j]}" = home-manager ] && printf 'hm_node=%s\n' "${ROOT_NODES[$j]}"
    j=$((j + 1))
  done
  if [[ " ${LOCK_NAMES[*]} " = *" nixpkgs_2 "* ]]; then
    printf 'has_nixpkgs_2=yes\n'
  else
    printf 'has_nixpkgs_2=no\n'
  fi
)"
expect_sub 'read_flake_lock：真实 lock 解析 rc0' "$out" 'rc0'
expect_eq 'read_flake_lock：真实 root 输入全集（lock 文件序）' \
  "$(printf '%s\n' "$out" | sed -n 's/^roots=//p')" \
  'home-manager nixpkgs nixpkgs-stable nixvim'
# 节点数与 40 位 rev 完整性单独断言（sed 提取后算术比较）
nodes_n="$(printf '%s\n' "$out" | sed -n 's/^nodes=//p')"
if [ "${nodes_n:-0}" -gt 4 ]; then ok 'read_flake_lock：真实 lock 含传递节点'; else bad "read_flake_lock：传递节点缺失（nodes=${nodes_n}）"; fi
expect_eq 'read_flake_lock：rev 均为 40 位 hex' "$(printf '%s\n' "$out" | sed -n 's/^rev40=//p')" "$nodes_n/$nodes_n"
hm_node="$(printf '%s\n' "$out" | sed -n 's/^hm_node=//p')"
case "$hm_node" in
  home-manager*) ok "read_flake_lock：home-manager 节点（$hm_node）" ;;
  *) bad "read_flake_lock：home-manager 映射异常：[$hm_node]" ;;
esac
expect_eq 'read_flake_lock：nixvim 自带 nixpkgs_2 在节点表' "$(printf '%s\n' "$out" | sed -n 's/^has_nixpkgs_2=//p')" yes
BADLOCK="$(mktemp -d)" || exit 1
: >"$BADLOCK/flake.lock"
out="$(cd "$BADLOCK" && read_flake_lock 2>/dev/null)"; rc=$?
expect_rc 'read_flake_lock：空 lock 须拒绝（fail-loud）' 1 "$rc"
rm -rf "$BADLOCK"
expect_eq 'lock_date：epoch → UTC 日期（GNU/BSD 双语法其一）' "$(lock_date 1750000000)" 2025-06-15
expect_eq 'lock_date：epoch 0' "$(lock_date 0)" 1970-01-01
expect_eq 'lock_date：空 epoch → -' "$(lock_date '')" -
flk() { # fixture 下跑 cmd_flake（repo_check 打桩——fixture 目录无 flake.nix/meta.json）
  (
    cd "$FIX" || exit 9
    repo_check() { :; }
    cmd_flake "$@"
  )
}
out="$(flk)"; rc=$?
expect_rc 'cmd_flake：fixture rc=0' 0 "$rc"
expect_sub 'cmd_flake：表头' "$out" 'flake 输入（flake.lock 锁定'
expect_eq 'cmd_flake：fixture 表内容（空白归一）' "$(printf '%s\n' "$out" | grep '^  ' | sed 's/^ *//' | tr -s ' ')" 'nixpkgs 1111111 2025-06-15 - -
nixpkgs-stable 2222222 2025-06-15 - -
home-manager 3333333 2025-06-15 - -
nixvim 4444444 2025-06-15 - -'
out="$(flk --all)"; rc=$?
expect_rc 'cmd_flake：--all rc=0' 0 "$rc"
expect_sub 'cmd_flake：--all 传递输入头（fixture 无传递节点，仅头行）' "$out" '传递输入（上游 flake 自带锁定'
out="$(flk -a)"; rc=$?
expect_rc 'cmd_flake：-a 短旗标 rc=0' 0 "$rc"
expect_sub 'cmd_flake：-a 等价 --all' "$out" '传递输入（上游 flake 自带锁定'
out="$(cd "$REPO" && cmd_flake)"; rc=$?
expect_rc 'cmd_flake：仓库真实 lock rc=0' 0 "$rc"
for k in home-manager nixpkgs nixpkgs-stable nixvim; do
  expect_contains "cmd_flake：真实表含 $k" "$out" "$k"
done
out="$(cd "$REPO" && cmd_flake --all)"; rc=$?
expect_rc 'cmd_flake：真实 --all rc=0' 0 "$rc"
expect_contains 'cmd_flake：--all 含 nixvim 自带 nixpkgs_2' "$out" nixpkgs_2
out="$(flk --bogus 2>/dev/null)"; rc=$?
expect_rc 'cmd_flake：未知选项须拒绝' 1 "$rc"
out="$(flk extra 2>/dev/null)"; rc=$?
expect_rc 'cmd_flake：位置参数须拒绝' 1 "$rc"

jq -cS '.nodes.workspace = .nodes.root | del(.nodes.root) | .root = "workspace"' "$FIX/flake.lock" >"$WORK/flake.lock"
out="$(cd "$WORK" && read_flake_lock && printf '%s' "${ROOT_KEYS[*]}")"; rc=$?
expect_rc 'lock：紧凑排版及非默认 root 可读' 0 "$rc"
expect_eq 'lock：按 root 字段读取输入映射' "$out" 'home-manager nixpkgs nixpkgs-stable nixvim'
cat "$FIX/flake.lock" "$FIX/flake.lock" >"$WORK/flake.lock"
out="$(cd "$WORK" && read_flake_lock 2>/dev/null)"; rc=$?
expect_rc 'lock：多个 JSON 文档须拒绝' 1 "$rc"

finish_tests
