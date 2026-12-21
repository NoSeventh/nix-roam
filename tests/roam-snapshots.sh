#!/usr/bin/env bash
# Synthetic histories, no store paths or real accounts are activated.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
cli="$repo/packages/roam.sh"
# shellcheck source=/dev/null
source "$repo/tests/fixture-helpers.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-snapshots: failed at line $LINENO" >&2' ERR
umask 077
export HOME="$work/home" TZ=UTC0 LC_ALL=C ROAM_LIB_DIR="$work/lib"
cd "$work"
mkdir tools "$HOME"
# Exercise the non-root path in root-only build sandboxes.
fixture_copy_roam_lib "$repo" "$ROAM_LIB_DIR" --non-root
# A fixed clock also tests the strict cutoff at exactly 90 days.
export REAL_DATE REAL_UNLINK
REAL_DATE="$(command -v date)"
REAL_UNLINK="$(command -v unlink)"
fixture_stub tools/date <<'STUB'
if [ "$*" = +%s ]; then echo 1767225600; else exec "$REAL_DATE" "$@"; fi
STUB
fixture_stub tools/unlink <<'STUB'
[[ "$PWD" = "$XDG_STATE_HOME/nix-roam/transactions/prune-"* ]] || exit 91
test -d "$XDG_STATE_HOME/nix-roam/transactions/writer.lock" || exit 92
if [ "${FAIL:-}" = remove ]; then exit 93; fi
exec "$REAL_UNLINK" "$@"
STUB
export PATH="$work/tools:$PATH"
host="$(fixture_host_target)"
count=0
secret="canary$RANDOM$RANDOM"
# shellcheck source=/dev/null
source "$repo/tests/file-audit.sh"
setup() {
  export XDG_STATE_HOME="$HOME/$1"
  root="$XDG_STATE_HOME/nix-roam"
  tx="$root/transactions"
  snaps="$root/snapshots"
  mkdir -p "$tx" "$snaps"
}
run() {
  local expected="$1" msg="$2" rc=0
  shift 2
  bash "$cli" prune --snapshots "$@" > report 2>&1 || rc=$?
  fixture_assert_report report "$expected" "$rc" "$msg" "$secret" || exit 1
  count=$((count+1))
}
checksum() { fixture_write_sha256 "$1.json" "$1.sha256"; }
make_snapshot() {
  local dir="$snaps/$1" created digest
  mkdir -p "$dir/files"
  printf '%s\n' "$secret" > "$dir/files/0"
  digest="$(sha256sum <"$dir/files/0")"
  created="$(date -d "@$((1767225600 - $3*86400))" +%Y%m%d-%H%M%S)"
  jq -n --arg host "$host" --arg home "$HOME" --argjson uid "$EUID" --arg id "$1" \
    --arg purpose "$2" --arg created "$created" --arg sha "${digest%% *}" '
    {version:1,kind:"snapshot",$id,$created,$host,$home,$uid,generation:"-",
     files:[{path:".profile",scope:"home",type:"file",mode:"600",blob:0,sha256:$sha}]} +
      (if $purpose=="legacy" then {} elif $purpose=="adopted" then {kind:"adopted"}
       else {purpose:$purpose} end)' > "$dir/manifest.json"
  checksum "$dir/manifest"
}
setup defaults
for spec in manual:10 pre-restore:5 pre-uninstall:3; do
  for ((i=0; i<=${spec#*:}; i++)); do
    printf -v id '20240101-0000%02d.%08d' "$i" "${spec#*:}"
    make_snapshot "$id" "${spec%:*}" "$((500-i))"
  done
done
run 0 '候选快照 3 份' --dry-run
for purpose in manual pre-restore pre-uninstall; do grep -q "清理 .* $purpose " report; done
run 0 '候选快照 0 份' --older-than 500d --dry-run

setup history
old=20240101-000001.00000001
new=20240101-000002.00000002
edge=20240101-000003.00000003
source_id=20240101-000004.00000004
safety=20240101-000005.00000005
legacy=20240101-000006.00000006
adopted=20240101-000007.00000007
make_snapshot "$old" manual 91
make_snapshot "$new" manual 1
make_snapshot "$edge" manual 90
# Transaction plans include the snapshot policy. An empty days argument
# must retain the manual 90-day boundary even though journals use 180.
check_snapshot_policy() {
  local now=0 days=999 keep=999 mode=migrations plan=sentinel list=false rows
  rows="$(history_plan transactions 1767225600 '' 1)"
  jq -e --arg old "$old" --arg edge "$edge" '
    (.snapshots.rows | map({key:.id, value:.reason}) | from_entries) |
    .[$old]=="清理" and .[$edge]=="期限内"
  ' <<< "$rows" >/dev/null
  rows="$(snapshot_plan 1767225600 89 1)"
  snapshot_report "$rows" true > "$work/snapshot-report"
  grep -q '候选快照 2 份' "$work/snapshot-report"
  grep -Fq "最低份数  $new" "$work/snapshot-report"
  test "$now:$days:$keep:$mode:$plan:$list" = 0:999:999:migrations:sentinel:false
}
(
  # shellcheck source=/dev/null
  source "$cli"
  life_init "$host" read
  cd "$root"
  check_snapshot_policy
)
count=$((count+1))
make_snapshot "$source_id" manual 300
make_snapshot "$safety" legacy 400
make_snapshot "$legacy" legacy 500
make_snapshot "$adopted" adopted 600
echo "$secret" > "$root/switch-20200101-000000.log"
mkdir "$tx/restore.pending"
plan="$tx/restore.pending/plan"
jq -n --arg host "$host" --arg home "$HOME" --argjson uid "$EUID" --arg source "$source_id" \
  --arg safety "$safety" --arg sourceHash "$(cat "$snaps/$source_id/manifest.sha256")" \
  --arg safetyHash "$(cat "$snaps/$safety/manifest.sha256")" \
  '{version:1,$host,$home,$uid,$source,$safety,$sourceHash,$safetyHash,steps:"",conflicts:0}' > "$plan.json"
checksum "$plan"
run 1 '未完成的恢复' --yes --keep 1
mkdir "$tx/restore-cancelled.12345678"
record="$tx/restore-cancelled.12345678/record"
mv "$tx/restore.pending" "$record"
audit_begin "$work"
run 0 '候选快照 1 份' --list --keep 1
grep -q "引用 source  $source_id" report
grep -q "引用 pre-restore  $safety  pre-restore" report
grep -q "接管  $adopted" report
grep -q "旧版或未知  $legacy" report
grep -q "期限内  $edge" report
run 0 '已取消' --keep 1 </dev/null
run 0 '已取消' --keep 1 <<< n
audit_end readonly
run 1 '不能混用' --logs
run 1 '实际清理' --dry-run --yes
mkdir "$tx/writer.lock"
run 1 '写入锁已存在' --keep 1 --yes
rmdir "$tx/writer.lock"
echo damaged >> "$record/plan.sha256"
run 1 '事务摘要不符' --keep 1 --yes
checksum "$record/plan"
mv "$snaps/$source_id" saved
run 1 '引用缺失' --keep 1 --yes
mv saved "$snaps/$source_id"
cp "$record/plan.json" original
jq '.sourceHash="wrong"' original > "$record/plan.json"
checksum "$record/plan"
run 1 '引用缺失' --keep 1 --yes
cp original "$record/plan.json"
checksum "$record/plan"
touch "$snaps/$old/.other"
run 1 '未知内容' --keep 1 --yes
rm "$snaps/$old/.other"
mv "$snaps/$old/files/0" blob
ln -s "$work/blob" "$snaps/$old/files/0"
run 1 '链接数' --keep 1 --yes
rm "$snaps/$old/files/0"
mv blob "$snaps/$old/files/0"
ln "$snaps/$old/files/0" alias
run 1 '链接数' --keep 1 --yes
rm alias
# Replacing even a byte-identical directory invalidates the confirmed plan.
mkfifo input output
exec 7<>input 8<>output
bash "$cli" prune --snapshots --keep 1 <&7 >&8 2>&1 &
pid=$!
while read -r -t 20 line <&8; do
  if [[ "$line" = *'候选快照'* ]]; then break; fi
done
[[ "$line" = *'候选快照'* ]]
mv "$snaps/$old" saved
cp -a saved "$snaps/$old"
echo y >&7
rc=0
wait "$pid" || rc=$?
test "$rc" = 1
read -r -t 10 line <&8
[[ "$line" = *'引用已变化'* ]]
exec 7>&- 8>&-
test ! -e "$tx/writer.lock"
count=$((count+1))
audit_begin "$work"
run 0 '已清理 1 份' --keep 1 <<< y
audit_end snapshots history/nix-roam/snapshots "history/nix-roam/snapshots/$old" "history/nix-roam/snapshots/$old/*"
test ! -e "$snaps/$old"
bash "$cli" backup --verify >/dev/null
run 0 '候选快照 0 份' --keep 1 --yes
make_snapshot "$old" manual 120
FAIL=remove run 1 '清理失败' --keep 1 --yes
test -d "$tx/prune-$old"
test ! -e "$snaps/$old"
test ! -e "$tx/writer.lock"
bash "$cli" backup --verify >/dev/null
run 0 '上次清理中断' --list

# A historical restore may reference an earlier installation's baseline.
# The archive has a different digest from the current one.
setup reinstalled
make_snapshot "$old" manual 120
make_snapshot "$new" manual 3
make_snapshot "$safety" pre-restore 250
make_snapshot "$edge" pre-uninstall 450
archive="$tx/uninstall-complete.12345678/record"
record="$tx/restore-complete.12345678/record"
mkdir -p "$archive" "$record"
for dir in "$archive" "$root"; do
  make_snapshot "$legacy" legacy 500
  mv "$snaps/$legacy" "$dir/baseline"
  file="$dir/baseline/manifest"
  jq --arg name "${dir##*/}" '.id="baseline"|.kind="baseline"|.git=$name' "$file.json" > temp
  mv temp "$file.json"
  checksum "$file"
  jq -n --arg home "$HOME" --arg host "$host" --arg user "$(id -un)" --argjson uid "$EUID" \
    --arg manifestSha256 "$(cat "$file.sha256")" \
    '{version:1,$host,$home,$uid,$user,$manifestSha256,origin:"baseline",reference:"baseline",generation:"current"}' \
    > "$dir/installation.json"
done
checksum "$archive/installation"
jq -n --arg record "$(cat "$archive/installation.sha256")" --arg safety "$edge" \
  --arg hash "$(cat "$snaps/$edge/manifest.sha256")" \
  '{version:1,$record,$safety,$hash,steps:"",others:"test"}' > "$archive/plan.json"
checksum "$archive/plan"
jq -n --arg home "$HOME" --arg host "$host" --argjson uid "$EUID" --arg safety "$safety" \
  --arg sourceHash "$(cat "$archive/baseline/manifest.sha256")" \
  --arg safetyHash "$(cat "$snaps/$safety/manifest.sha256")" \
  '{version:1,$host,$home,$uid,$safety,source:"baseline",$sourceHash,$safetyHash,steps:"",conflicts:0}' \
  > "$record/plan.json"
checksum "$record/plan"
run 0 '候选快照 1 份' --list --keep 1
grep -q "引用 pre-uninstall  $edge" report
grep -q "引用 pre-restore  $safety" report
mv "$archive/installation.json" saved-install
ln -s "$work/saved-install" "$archive/installation.json"
run 1 '链接数' --keep 1 --yes
rm "$archive/installation.json"
mv saved-install "$archive/installation.json"
cp "$archive/plan.json" valid
jq '.safety="../outside"' valid > "$archive/plan.json"
checksum "$archive/plan"
run 1 '引用缺失' --keep 1 --yes
mv valid "$archive/plan.json"
checksum "$archive/plan"
echo corrupted >> "$root/installation.json"
run 1 '安装记录身份异常' --keep 1 --yes
test -d "$snaps/$old"
echo "roam-snapshots: $count passed, 0 failed"
