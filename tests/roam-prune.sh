#!/usr/bin/env bash
# Only disposable logs may reach unlink. Stubs also exercise TOCTOU checks
# without races or sleeps. No mounted storage or actual credentials required.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
cli="$repo/packages/roam.sh"
# shellcheck source=/dev/null
source "$repo/tests/fixture-helpers.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-prune: failed at line $LINENO" >&2' ERR
umask 077
export HOME="$work/home" XDG_STATE_HOME="$work/home/状态 dir"
export ROAM_LIB_DIR="$work/lib"
cd "$work"
root="$XDG_STATE_HOME/nix-roam"
tx="$root/transactions"
mkdir "$HOME" tools
# Simulate mountinfo and, in root-only build sandboxes, a regular caller.
fixture_copy_roam_lib "$repo" "$ROAM_LIB_DIR" --non-root --mountinfo "$work/mountinfo"
echo '1 0 1:0 / / rw - rootfs rootfs rw' > mountinfo
export REAL_UNLINK
REAL_UNLINK="$(command -v unlink)"
fixture_stub tools/date <<'STUB'
if [ "$*" = +%s ]; then echo tick >> "$HOME/../clock"; fi
echo 1800000000
STUB
fixture_stub tools/unlink <<'STUB'
set -eu
test "$PWD" = "$XDG_STATE_HOME/nix-roam"
test -d transactions/writer.lock
case "${INJECT:-}" in
  fail) exit 71 ;;
  signal) kill -TERM "$PPID"; exit 72 ;;
  change) echo changed >> switch-20250101-000001.log ;;
esac
exec "$REAL_UNLINK" "$@"
STUB
fixture_stub_forbidden "$work/tools" "$HOME/forbidden" 88 nix sudo sshfs git curl
export PATH="$work/tools:$PATH"
count=0
secret="private$RANDOM$RANDOM"
run() {
  local rc=0 expected="$1" msg="$2"
  shift 2
  bash "$cli" prune "$@" > report 2>&1 || rc=$?
  fixture_assert_report report "$expected" "$rc" "$msg" "$secret" "$HOME/forbidden" || exit 1
  count=$((count+1))
}
run 0 '只读预览' --help </dev/null
run 0 '候选日志 0' --list
run 0 '候选日志 0' --logs --yes
test ! -e "$XDG_STATE_HOME"
for bad in 0d -1d 999999d 1 +1d 2w 01d; do run 1 'older-than' --older-than "$bad"; done
run 1 'keep' --keep 0
run 1 'keep' --keep 2 --keep 3
run 1 'older-than' --older-than
run 1 '不能混用' --snapshots --logs
run 1 '参数错误' --all
run 1 '实际清理' --yes
run 1 '实际清理' --logs --yes --dry-run
run 1 '实际清理' --logs --yes --list
run 1 '不能混用' --list --dry-run
mkdir -p "$root"/{baseline,backups,snapshots/old,transactions/restore-complete.abc}
touch "$root/installation.json" "$root/mnt.lock" "$HOME/.profile.backup" "$HOME/.bashrc.bak-20250101-120000"
for file in baseline/manifest.json backups/local.x86_64-linux.json.abc snapshots/old/manifest.json \
    transactions/restore-complete.abc/plan.json mnt.log "$secret.log" 'odd name.log' \
    $'other\ndelete switch switch-20250101-000001.log' switch-20250230-010101.log \
    switch-20250101-010101.short.log switch-20250101-010101.log.backup; do
  echo "$secret" > "$root/$file"
  touch -d @1600000000 "$root/$file"
done
# Legacy and current names, strict cutoff, future mtime and ties.
for kind in linux rollback switch doctor mnt-start mnt-stop; do
  for n in 1 2 3 4 5 6; do
    file="$root/$kind-20250101-00000$n.log"
    echo "$secret" > "$file"
    chmod 644 "$file"
    touch -d "@$((1800000000 - (100-n)*86400))" "$file"
  done
done
for suffix in abc12345 def67890; do
  touch -d "@$((1800000000-30*86400))" "$root/switch-20250101-000007.$suffix.log"
done
touch -d @1900000000 "$root/doctor-20250101-000007.log"
touch -d @1600000000 "$root/switch-20250101-000000.log"
chmod 400 "$root/switch-20250101-000000.log"
ln "$root/mnt.log" "$root/switch-20250101-000008.log"
ln -s "$root/mnt.log" "$root/switch-20250101-000009.log"
mkfifo "$root/switch-20250101-000010.log"
mkdir "$root/switch-20250101-000011.log"
touch -d @1600000000 "$root/switch-20250101-000012.log"
chmod 666 "$root/switch-20250101-000012.log"
# shellcheck source=/dev/null
source "$repo/tests/file-audit.sh"
export LC_ALL=C
audit_begin "$work"
# A caller's locals must not replace explicit inputs or receive the result.
check_log_policy() {
  local now=0 days=999 keep=999 pattern=never plan=sentinel list=true rows
  rows="$(prune_plan 1800000000 30 1)"
  test "$(grep -c '^delete ' <<< "$rows")" = 32
  rows="$(prune_plan 1800000000 '' '')"
  prune_report "$rows" false > "$work/log-report"
  grep -q '候选日志 13 份' "$work/log-report"
  grep -q '待清理 switch-20250101-000001.log' "$work/log-report"
  test "$now:$days:$keep:$pattern:$plan:$list" = 0:999:999:never:sentinel:true
}
(
  # shellcheck source=/dev/null
  source "$cli"
  cd "$root"
  check_log_policy
)
count=$((count+1))
run 0 '候选日志 13 份'
run 0 'linux  共 6  保留 3  待清理 3' --list
run 0 'snapshots  1 项' --list
run 0 'switch  共 8  保留 5  待清理 3' --list --logs
if grep -Eq 'snapshots|20250101' report; then exit 1; fi
run 0 '候选日志 32 份' --dry-run --keep 1 --older-than 30d
run 0 '候选日志 0 份' --logs --dry-run --older-than 99d
run 0 '候选日志 6 份' --logs --dry-run --older-than 98d
run 0 '已取消' --logs </dev/null
run 0 '已取消' --logs <<< no
audit_end preview
audit_begin "$work"
# The locked rescan must use the preview clock even across confirmation.
: > clock
run 0 '已清理 13 份' --logs <<< y
test "$(cat clock)" = tick
count=$((count+1))
allowed=()
for kind in linux rollback switch; do
  for n in 1 2 3; do allowed+=("状态 dir/nix-roam/$kind-20250101-00000$n.log"); done
done
for kind in doctor mnt-start mnt-stop; do allowed+=("状态 dir/nix-roam/$kind-20250101-000001.log"); done
allowed+=("状态 dir/nix-roam/doctor-20250101-000002.log")
# audit_snapshot uses %q to render names.
for i in "${!allowed[@]}"; do
  test ! -e "$HOME/${allowed[$i]}"
  printf -v quoted '%q' "${allowed[$i]}"
  allowed[i]="${quoted//\\/\\\\}"
done
audit_end prune "${allowed[@]}"
run 0 '候选日志 0 份' --logs --yes
test ! -e "$tx/writer.lock"

for name in restore.pending uninstall.pending initial writer.lock; do
  mkdir "$tx/$name"
  run 0 '候选日志' --dry-run --keep 1
  if [ "$name" = writer.lock ]; then msg=写入锁已存在; else msg=未完成; fi
  run 1 "$msg" --logs --yes --keep 1
  rmdir "$tx/$name"
done
test ! -e "$tx/writer.lock"
mv "$root" saved
ln -s "$work/saved" "$root"
run 1 '拒绝经过符号链接' --logs --yes --keep 1
"$REAL_UNLINK" "$root"
mv saved "$root"
chmod 777 "$root"
run 1 '状态目录不能' --logs --yes --keep 1
chmod 700 "$root"
printf '2 1 1:0 / %s/nested rw - rootfs rootfs rw\n' "${root// /\\040}" >> mountinfo
run 1 '挂载点' --logs --yes --keep 1
sed -i '$d' mountinfo

# Pause after rendering the report but before taking the lock. Replacing
# an inode with the same bytes, permissions and mtime must invalidate it.
mkfifo input output
exec 7<>input 8<>output
bash "$cli" prune --logs --keep 1 <&7 >&8 2>&1 &
pid=$!
while read -r -t 10 line <&8; do
  if [[ "$line" = *'候选日志'* ]]; then break; fi
done
[[ "$line" = *'候选日志'* ]]
test ! -e "$tx/writer.lock"
target="$root/doctor-20250101-000003.log"
mv "$target" original
cp -p original "$target"
echo y >&7
rc=0
wait "$pid" || rc=$?
test "$rc" = 1
read -r -t 10 line <&8
[[ "$line" = *'清单已变化'* ]]
test -f "$target"
test ! -e "$tx/writer.lock"
count=$((count+1))
exec 7>&- 8>&-

# Deterministic order for a partial failure, then a retry on the new plan.
export XDG_STATE_HOME="$work/partial"
root="$XDG_STATE_HOME/nix-roam"
tx="$root/transactions"
mkdir -p "$root"
for i in 1 2 3; do
  touch -d "@$((1600000000+i))" "$root/switch-20250101-00000$i.log"
done
INJECT=fail run 1 '删除失败，已清理 0 份' --logs --yes --keep 1
test ! -e "$tx/writer.lock"
INJECT=signal run 143 '' --logs --yes --keep 1
test ! -e "$tx/writer.lock"
INJECT=change run 1 '日志已变化，停止清理，已清理 1 份' --logs --yes --keep 1
test ! -f "$root/switch-20250101-000002.log"
grep -qx changed "$root/switch-20250101-000001.log"
test ! -e "$tx/writer.lock"
run 0 '已清理 1 份' --logs --yes --keep 1
test -f "$root/switch-20250101-000001.log"
echo "roam-prune: $count passed, 0 failed"
