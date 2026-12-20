#!/usr/bin/env bash
# Shell 函数替身通过被测命令间接调用，子 shell 中的环境修改仅在该用例内有效。
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1

# --- load_hm_generations（home-manager generations 文本解析；PATH 注入假命令）---
# stub 的 shebang 取 $BASH（当前 bash 的绝对路径）：构建沙箱没有 /usr/bin/env，
# 固定 #!/usr/bin/env bash 会让 stub 在 flake checks 里跑不起来（2026-09-28 实测）。
STUBBIN="$(mktemp -d)" || exit 1
# shellcheck disable=SC2016  # 单引号里的 $HM_STUB_FILE 是刻意的：stub 本体需字面量、其运行期才展开
printf '#!%s\ncat "$HM_STUB_FILE"\n' "$BASH" > "$STUBBIN/home-manager"
chmod +x "$STUBBIN/home-manager"
out="$(
  PATH="$STUBBIN:$PATH"
  export HM_STUB_FILE="$FIX/hm-generations.txt"
  if load_hm_generations; then printf 'rc0\n'; else printf 'rc1\n'; fi
  printf 'current=%s\n' "$GEN_CURRENT"
  printf 'n=%s\n' "${#GEN_IDS[@]}"
  printf 'ids=%s\n' "${GEN_IDS[*]}"
  if [ "${GEN_PATHS[0]}" = "${GEN_PATHS[2]}" ]; then printf 'dup=same\n'; else printf 'dup=diff\n'; fi
)"
expect_eq 'load_hm_generations：fixture 全字段（含同路径重复世代）' "$out" 'rc0
current=0
n=5
ids=23 22 21 20 19
dup=same'
out="$(
  PATH="$STUBBIN:$PATH"
  export HM_STUB_FILE=/dev/null
  if load_hm_generations; then printf 'rc0\n'; else printf 'rc1\n'; fi
)"
expect_eq 'load_hm_generations：无世代/无 current 标记 → rc1' "$out" 'rc1'

# Check drift against a fixture outside the checkout, without activating anything.
drift_stub() (
  PATH="$STUBBIN:$PATH"
  export XDG_STATE_HOME="$WORK/state"
  export HM_STUB_FILE="$FIX/hm-generations.txt"
  standalone_target() { printf '%s' x86_64-linux; }
  nix() {
    [ "$*" = 'eval --raw path:./.#homeConfigurations.x86_64-linux.activationPackage.outPath' ] || return 1
    printf '%s' "$expected_path"
  }
  load_hm_generations || exit 1
  compute_drift || exit 1
  printf '%s' "$DRIFT_VERDICT"
)
expected_path=/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-home-manager-generation
expect_sub 'status：当前世代路径一致' "$(drift_stub)" '一致'
expected_path=/nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-home-manager-generation
expect_sub 'status：匹配历史世代' "$(drift_stub)" '历史世代 id 22'
expected_path=/nix/store/other-home-manager-generation
expect_sub 'status：新路径尚未激活' "$(drift_stub)" '漂移'
out="$(PATH="$STUBBIN:$PATH" HM_STUB_FILE="$FIX/hm-generations.txt" cmd_rollback --list)"
expect_sub 'rollback：列出当前 HM 世代' "$out" '（当前）'
expect_sub 'rollback：列出较早世代' "$out" 'id 19'

# Run the actual command handlers without probing a live checkout or network.
mkdir "$WORK/repo" || exit 1
cp "$FIX/meta-good/meta.json" "$WORK/repo/meta.json" || exit 1
touch "$WORK/repo/flake.nix" || exit 1
diagnostic() (
  cd "$WORK/repo" || exit 9
  export XDG_STATE_HOME="$WORK/state"
  : > "$WORK/calls"
  standalone_target() { printf '%s' x86_64-linux; }
  id() { echo tester; }
  df() { printf 'fixture 50000000 0 50000000 0%% /nix\n'; }
  doctor_profile() { :; }
  curl() { touch "$WORK/probed"; echo 200; }
  home-manager() {
    echo "$*" >> "$WORK/calls"
    cat "$generations"
  }
  nix() {
    if [[ "$*" == *--offline* ]]; then touch "$WORK/offline"; fi
    echo nix >> "$WORK/calls"
    printf '%s' "$expected_path"
  }
  "$@"
)
generations="$FIX/hm-generations.txt"
expected_path=/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-home-manager-generation
for cmd in cmd_status cmd_doctor; do
  out="$(diagnostic "$cmd")"; rc=$?
  expect_rc "$cmd 成功" 0 "$rc"
  expect_sub "$cmd 比对当前世代" "$out" '一致'
  expect_eq "$cmd 只读一次世代并求值一次" "$(cat "$WORK/calls")" 'generations
nix'
done
expected_path=/nix/store/other-home-manager-generation
out="$(diagnostic cmd_doctor)"; rc=$?
expect_rc 'doctor 仅提醒时成功' 0 "$rc"
expect_sub 'doctor 报告漂移' "$out" '1 项提醒'
rm "$WORK/probed" || exit 1
out="$(diagnostic cmd_doctor --offline)" || exit 1
expect_sub "doctor 离线模式" "$out" "跳过镜像探测"
[ ! -e "$WORK/probed" ] && [ -f "$WORK/offline" ] || exit 1
mkdir -p "$WORK/state/home-manager/gcroots" "$WORK/previous"
link="$WORK/state/home-manager/gcroots/current-home"
ln -s "$WORK/previous" "$link"
expected_path=/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-home-manager-generation
out="$(diagnostic cmd_status)"
expect_sub 'status 使用实际激活记录' "$out" 'previous'
out="$(diagnostic cmd_doctor --offline)"; rc=$?
expect_rc 'doctor 拒绝把未激活世代当作当前环境' 1 "$rc"
expect_sub 'doctor 提示激活记录不一致' "$out" '激活记录不一致'
rm "$link"
generations=/dev/null
out="$(diagnostic cmd_doctor)"; rc=$?
expect_rc 'doctor 拒绝空世代' 1 "$rc"
expect_eq 'doctor 空世代不重复读取或求值' "$(cat "$WORK/calls")" generations

finish_tests
