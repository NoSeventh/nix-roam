#!/usr/bin/env bash
# Genuine recovery plans in disposable state, with a fixed retention clock.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
cli="$repo/packages/roam.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-history: failed at line $LINENO" >&2' ERR
umask 077
export HOME="$work/home" XDG_STATE_HOME="$work/home/state" ROAM_LIB_DIR="$work/lib" LC_ALL=C TZ=UTC0
unset ROAM_MNT_MOUNT_POINT ROAM_MNT_STATE_DIR
cd "$work"
mkdir "$HOME" lib tools repo
for script in "$repo"/packages/roam/*.sh; do
  # shellcheck disable=SC2016
  sed 's/"$EUID" != 0/1 != 0/' "$script" > "lib/${script##*/}"
done
export REAL_DATE REAL_UNLINK
REAL_DATE="$(command -v date)"
REAL_UNLINK="$(command -v unlink)"
printf '#!%s\n' "$BASH" > tools/date
cat >> tools/date <<'STUB'
if [ "$*" = +%s ]; then echo 1767225600; else exec "$REAL_DATE" "$@"; fi
STUB
printf '#!%s\n' "$BASH" > tools/unlink
cat >> tools/unlink <<'STUB'
test -d "$XDG_STATE_HOME/nix-roam/transactions/writer.lock" || exit 91
if [ "${STOP:-}" = "$1" ]; then exit 92; fi
exec "$REAL_UNLINK" "$@"
STUB
# The Nix check has no host findmnt. Keep unrelated mount warnings out
# of the history-only reminder count and isolate the SSHFS status probe.
printf '#!%s\n' "$BASH" > tools/findmnt
cat >> tools/findmnt <<'STUB'
[ "$*" = '-rn --nocanonicalize --output TARGET,FSTYPE' ] || exit 92
echo '/ ext4'
STUB
chmod +x tools/*
export PATH="$work/tools:$PATH"
root="$XDG_STATE_HOME/nix-roam"
tx="$root/transactions"
copies="$root/backups"
count=0
secret="canary$RANDOM$RANDOM"
# shellcheck source=/dev/null
source "$repo/tests/file-audit.sh"
run() {
  local expected="$1" msg="$2" rc=0
  shift 2
  bash "$cli" "$@" > report 2>&1 || rc=$?
  if grep -qF "$secret" report; then exit 1; fi
  if [ "$rc" != "$expected" ] || ! grep -qF -- "$msg" report; then
    cat report >&2
    echo "expected $expected $msg for $*" >&2
    exit 1
  fi
  count=$((count+1))
}
run 0 '候选恢复记录 0' prune --transactions --list
run 0 '候选迁移备份 0' prune --migrations --dry-run
test ! -e "$XDG_STATE_HOME"
run 1 '不能混用' prune --logs --transactions
run 1 '不能混用' prune --migrations --snapshots
run 1 '不能混用' prune --transactions --migrations
run 1 '实际清理' prune --transactions --list --yes
run 1 '实际清理' prune --migrations --dry-run --yes
cp "$repo/flake.nix" "$repo/flake.lock" repo/
jq --arg name "$(id -un)" '.username=$name' "$repo/meta.json" > repo/meta.json
mkdir repo/modules
cp "$repo/modules/registry.json" repo/modules/
for n in 1 2; do
  echo "$secret$n" > "$HOME/.bashrc"
  id="$(cd repo && bash "$cli" backup)"
  id="${id##*/}"
  rm "$HOME/.bashrc"
  (cd repo && bash "$cli" restore "$id" --yes) >/dev/null
  for dir in "$tx"/restore-complete.*; do mv "$dir" "original$n"; done
done
old="$(jq -r .source original1/record/plan.json)"
safety="$(jq -r .safety original1/record/plan.json)"
for group in complete cancelled; do
  for n in 1 2 3 4 5 6; do
    dir="$tx/restore-$group.0000000$n"
    if [ "$n" = 1 ]; then cp -a original1 "$dir"; else cp -a original2 "$dir"; fi
    if [ "$group" = cancelled ]; then rm "$dir"/record/done.*; fi
    touch -d "@$((1767225600-(190-n)*86400))" "$dir"
  done
done
mkdir "$copies"
chmod 755 "$copies"
for arch in x86_64-linux aarch64-linux; do
  for n in 1 2 3 4 5; do
    file="$copies/local.$arch.json.0000000$n"
    printf '{"host":"%s","modules":["legacy"],"updated":"%s"}\n' "$arch" "$secret" > "$file"
    touch -d "@$((1767225600-(182-n)*86400))" "$file"
  done
done
echo "$secret" > "$copies/local.x86_64-linux.json.old"
echo "$secret" > "$HOME/.bashrc.backup"
echo "$secret" > "$HOME/local.x86_64-linux.json"
touch -d '2020-01-01' "$root"/switch-20200101-00000{1,2,3,4,5,6}.log
audit_begin "$work"
run 0 '候选恢复记录 2 份' prune --transactions --list
for group in complete cancelled; do grep -q "清理  restore-$group.00000001" report; done
run 0 '候选恢复记录 0 份' prune --transactions --dry-run --older-than 189d
run 0 '候选迁移备份 2 份' prune --migrations --list
grep -q '期限内  local.aarch64-linux.json.00000002' report
run 0 '候选迁移备份 4 份' prune --migrations --dry-run --older-than 179d
run 0 '已取消' prune --transactions </dev/null
run 0 '已取消' prune --migrations <<< n
run 0 '日志 1  快照 0  恢复记录 2  迁移备份 2' doctor --safety
grep -q '有过期历史数据' report
grep -q '0 项失败 / 1 项提醒' report || { cat report >&2; exit 1; }
if grep -Eq 'restore-complete\.|local\.x86|switch-2020' report; then exit 1; fi
run 0 "引用 source  $old" prune --snapshots --list
audit_end readonly
# Leftovers from earlier releases cannot contain a reference if and
# only if the exact private wrapper is provably empty.
empty="$tx/restore-complete.88888888"
mkdir "$empty" "$tx/restore-cancelled.88888888" "$tx/uninstall-complete.88888888"
audit_begin "$work"
run 0 '空归档目录 3 项' doctor --safety
run 0 '候选恢复记录 2 份' prune --transactions --list
run 0 "引用 source  $old" prune --snapshots --list
audit_end empty-archives
touch "$empty/.unknown"
run 1 '校验失败' prune --transactions --yes
run 1 '引用校验失败' prune --snapshots --yes
test -f "$empty/.unknown"
rm "$empty/.unknown"
rmdir "$empty" "$tx/restore-cancelled.88888888" "$tx/uninstall-complete.88888888"
target="$copies/local.x86_64-linux.json.00000001"
mv "$target" saved
ln -s "$work/saved" "$target"
run 1 '校验失败' prune --migrations --yes
run 0 '迁移备份无法统计' doctor --safety
rm "$target"
ln saved "$target"
run 1 '校验失败' prune --migrations --yes
rm "$target"
mkfifo "$target"
run 1 '校验失败' prune --migrations --yes
rm "$target"
echo '{"host":"aarch64-linux","modules":[]}' > "$target"
run 1 '架构异常' prune --migrations --yes
mv saved "$target"
chmod 644 "$target"
run 1 '校验失败' prune --migrations --yes
chmod 600 "$target"
for name in restore.pending uninstall.pending initial writer.lock; do
  mkdir "$tx/$name"
  if [ "$name" = writer.lock ]; then msg=写入锁已存在; else msg=未完成; fi
  run 1 "$msg" prune --migrations --yes
  rmdir "$tx/$name"
done
# Replace the candidate with identical content after preview.
mkfifo input output
exec 7<>input 8<>output
bash "$cli" prune --migrations <&7 >&8 2>&1 &
pid=$!
while read -r -t 10 line <&8; do
  if [[ "$line" = *'候选迁移备份'* ]]; then break; fi
done
[[ "$line" = *'候选迁移备份'* ]]
test ! -e "$tx/writer.lock"
mv "$target" original
cp -p original "$target"
echo y >&7
rc=0
wait "$pid" || rc=$?
test "$rc" = 1
read -r -t 10 line <&8
[[ "$line" = *'已变化'* ]]
exec 7>&- 8>&-
test -f "$target"
audit_begin "$work"
run 0 '已清理 2 份迁移备份' prune --migrations <<< y
audit_end migrations state/nix-roam/backups/local.{x86_64,aarch64}-linux.json.00000001
test ! -e "$target"
test ! -e "$copies/local.aarch64-linux.json.00000001"
record="$tx/restore-complete.00000001/record"
mkdir "$tx/writer.lock"
run 1 '写入锁已存在' prune --transactions --yes
rmdir "$tx/writer.lock"
echo "$secret" > "$record/.extra"
run 1 '未知标记' prune --transactions --yes
rm "$record/.extra"
ln -s "$HOME" "$record/done.999"
run 1 '校验失败' prune --transactions --yes
rm "$record/done.999"
touch "$record/done.999"
run 1 '步骤和进度' prune --transactions --yes
rm "$record/done.999"
cp "$record/plan.sha256" digest
echo invalid > "$record/plan.sha256"
run 1 '事务摘要不符' prune --transactions --yes
mv digest "$record/plan.sha256"
mv "$root/snapshots/$old" missing
run 1 '引用缺失' prune --transactions --yes
mv missing "$root/snapshots/$old"
audit_begin "$work"
run 0 '已清理 2 份恢复记录' prune --transactions --yes
audit_end transactions state/nix-roam/transactions state/nix-roam/transactions/restore-{complete,cancelled}.00000001{,/*}
test ! -e "$record"
run 0 "最低份数  $old" prune --snapshots --list
grep -q "最低份数  $safety" report
grep -q "引用 source  $id" report
run 0 '日志 1  快照 0  恢复记录 0  迁移备份 0' doctor --safety
# A failed unlink must keep the detached journal and block further expiry.
STOP=plan.json run 1 '清理中断' prune --transactions --yes --keep 4
test ! -e "$tx/writer.lock"
test -f "$tx/prune-restore-cancelled.00000002/record/plan.json"
run 1 '清理中断' prune --snapshots --yes
run 1 '清理中断' prune --transactions --yes
run 0 '发现清理暂存' doctor --safety
echo "roam-history: $count passed, 0 failed"
