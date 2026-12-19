#!/usr/bin/env bash
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1
# shellcheck source=/dev/null
source "$REPO/home/session-path.bash" || exit 1

order_path() (
  PATH="$1"
  nix_roam_order_path /personal /profile /daemon
  nix_roam_order_path /personal /profile /daemon
  printf '%s' "$PATH"
)
expect_eq 'PATH：项目优先，消除 profile 重复，保留宿主顺序' \
  "$(order_path /profile:/project:/venv:/usr/local/bin:/personal:/usr/bin:/daemon:/bin:/profile)" \
  /project:/venv:/personal:/profile:/daemon:/usr/local/bin:/usr/bin:/bin
expect_eq 'PATH：无系统路径' "$(order_path /project)" /project:/personal:/profile:/daemon

cd "$WORK" || exit 1
bin="$WORK/.nix-profile/bin"
mkdir -p "$bin" shadow || exit 1
for cmd in bash git ssh curl jq gcc uname grep sed awk mktemp; do
  ln -s "$BASH" "$bin/$cmd" || exit 1
done
printf '#!%s\nexit 99\n' "$BASH" > shadow/git
chmod +x shadow/git
report() (
  out() { echo "info $*"; }
  ok() { echo "ok $*"; }
  warn() { echo "warn $*"; }
  fail() { echo "fail $*"; }
  HOME="$WORK"
  PATH="$WORK/shadow:$bin"
  doctor_profile
)
out="$(report)"
expect_sub 'doctor：命中用户 profile' "$out" "ok grep → $bin/grep"
expect_sub 'doctor：覆盖命令仅提示' "$out" "warn git → $WORK/shadow/git"
expect_sub 'doctor：外部别名不强制安装' "$out" 'info   · 可选外部命令 npm'
rm "$bin/ssh"
expect_sub 'doctor：缺少必要命令' "$(report)" 'fail 缺少 ssh'

# Only ssh-keygen may run. All other tools are existence probes.
ln -sf "$(command -v jq)" "$bin/jq"
ln -sf "$(command -v grep)" "$bin/grep"
for cmd in ssh sshfs findmnt flock mountpoint fusermount3; do
  printf '#!%s\necho called >> "%s/unexpected"\n' "$BASH" "$WORK" > "$bin/$cmd"
  chmod +x "$bin/$cmd"
done
printf '#!%s\n' "$BASH" > "$bin/ssh-keygen"
cat >> "$bin/ssh-keygen" <<'STUB'
echo "$*" >> queried
[ "$*" = "-F test.example -f $PWD/.ssh/known_hosts" ]
STUB
chmod +x "$bin/ssh-keygen"
mount_report() (
  standalone_target() { echo x86_64-linux; }
  ok() { echo "ok $*"; }
  warn() { echo "warn $*"; }
  fail() { echo "fail $*"; }
  HOME="$WORK"
  PATH="$bin"
  export mnt_remote='tester@test.example:/data'
  doctor_mount "$1"
)
file=local.x86_64-linux.json
echo '{"modules":[]}' > "$file"
expect_eq 'doctor：未选 mnt，跳过探测' "$(mount_report /missing)" ''
echo '{"modules":["mnt"]}' > "$file"
out="$(mount_report /dev/null)"
expect_sub 'doctor：可读写字符设备' "$out" 'ok mnt 当前用户可读写'
expect_sub 'doctor：仅查询用户主机表' "$out" '找到 test.example'
expect_eq 'doctor：仅查询一次' "$(cat queried)" "-F test.example -f $WORK/.ssh/known_hosts"
rm "$bin/fusermount3" "$bin/ssh-keygen"
out="$(mount_report /missing)"
expect_sub 'doctor：缺少 FUSE 条件' "$out" 'warn mnt 需要宿主提供 FUSE'
expect_sub 'doctor：缺少卸载工具' "$out" 'warn mnt 需要宿主提供可用的 fusermount'
expect_sub 'doctor：缺少 SSH 工具' "$out" 'fail mnt 缺少 ssh-keygen'
[ ! -e unexpected ] || bad '不应调用挂载或连接命令'
finish_tests
