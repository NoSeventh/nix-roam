#!/usr/bin/env bash
# Real CLI, private state, separate fake user and checkout. No Nix calls.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-restore: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/state"
state="$XDG_STATE_HOME/nix-roam"
tx="$state/transactions"
pending="$tx/restore.pending"
cli="$repo/packages/roam.sh"
mkdir -p "$HOME/.ssh" "$work/repo/modules" "$work/bin"
cp "$repo/flake.nix" "$work/repo/"
cat "$repo/flake.lock" > "$work/repo/flake.lock"
cp "$repo/modules/registry.json" "$work/repo/modules/"
cd "$work/repo"
jq --arg name "$(id -un)" '.username=$name' "$repo/meta.json" > meta.json
host="$(uname -m)-linux"
if [ "$host" = arm64-linux ]; then host=aarch64-linux; fi
file="local.$host.json"
printf '{"layout":"scenarios-v1","host":"%s","modules":["rust"]}\n' "$host" > "$file"
cp "$file" "$work/selection"
echo first > "$HOME/.bashrc"
echo second > "$HOME/.profile"
echo ssh > "$HOME/.ssh/config"
chmod 640 "$HOME/.bashrc"
chmod 600 "$HOME/.ssh/config"
ln -s missing "$HOME/.zshrc"
echo 'export GH_TOKEN=never-print-me' > "$HOME/.bash_login"
count=0
run() {
  local expect="$1" rc=0
  shift
  out="$(bash "$cli" "$@" </dev/null 2>&1)" || rc=$?
  [[ "$out" != *never-print-me* ]]
  if [ "$rc" != "$expect" ]; then
    printf 'expected %s got %s (%s)\n%s\n' "$expect" "$rc" "$*" "$out" >&2
    exit 1
  fi
  count=$((count+1))
}
snapshots() { bash "$cli" backup --list | wc -l; }
run 0 backup
run 0 restore --list
id="${out%%$'\t'*}"
(cd "$HOME" && bash "$cli" restore --list) >/dev/null
run 1 restore
run 1 restore ../outside --yes
cp meta.json "$work/meta"
jq '.username="wrong-login-fixture"' "$work/meta" > meta.json
run 1 restore "$id" --yes
cp "$work/meta" meta.json
run 1 restore --resume
run 1 restore --cancel
run 1 restore "$id" --replace ../outside --yes
run 1 restore "$id" --replace flake.lock --yes
run 1 restore "$id" --replace .zshrc --yes
run 1 restore "$id" --replace .bash_login --yes
rm "$HOME/.bashrc" "$HOME/.ssh/config" "$file"
rmdir "$HOME/.ssh"
echo later > "$HOME/.profile"
echo keep > "$HOME/.bash_profile"
echo 'new revision' >flake.lock
run 0 restore "$id" --dry-run
[[ "$out" == *补齐*".bashrc"* && "$out" == *保留*".profile"* ]]
run 0 restore "$id"
[ ! -e "$HOME/.bashrc" ] && [ ! -e "$file" ] && [ ! -e "$HOME/.ssh" ] || exit 1
[ "$(snapshots)" = 1 ]
run 2 restore "$id" --yes
grep -qx later "$HOME/.profile"
grep -qx keep "$HOME/.bash_profile"
grep -qx 'new revision' flake.lock
test "$(readlink "$HOME/.zshrc")" = missing
grep -qx first "$HOME/.bashrc"
grep -qx ssh "$HOME/.ssh/config"
test "$(stat -c %a "$HOME/.bashrc")" = 640
test "$(stat -c %a "$HOME/.ssh")" = 700
test "$(stat -c %a "$HOME/.ssh/config")" = 600
cmp "$file" "$work/selection"
[ "$(snapshots)" = 2 ]
run 0 restore "$id" --replace .profile --yes
grep -qx second "$HOME/.profile"
safety="$(printf '%s\n' "$out" | sed -n 's/^恢复前安全快照 //p')"
run 0 backup --verify "$safety"
run 0 restore "$id" --yes
[ "$(snapshots)" = 3 ]
run 0 restore "$safety" --replace .profile --yes
grep -qx later "$HOME/.profile"
run 0 restore "$id" --replace .profile --yes

# Simulate an I/O error on the second rename. No hooks inside production code.
export REAL_MV
REAL_MV="$(command -v mv)"
printf '#!%s\n' "$BASH" > "$work/bin/mv"
cat >> "$work/bin/mv" <<'STUB'
if [ "${FAIL:-}" = backup ] && [[ "${!#}" = */snapshots/* ]]; then exit 74; fi
if [ "${FAIL:-}" = archive ] && [[ "${!#}" = */restore-*.*/record ]]; then exit 71; fi
if [ "${!#}" = ./.profile ]; then
  case "${FAIL:-}" in
    before) exit 73 ;;
    signal) kill -TERM "$PPID"; exit 1 ;;
    after) "$REAL_MV" "$@"; exit 73 ;;
  esac
fi
exec "$REAL_MV" "$@"
STUB
chmod +x "$work/bin/mv"
export PATH="$work/bin:$PATH"
rm "$HOME/.bashrc" "$HOME/.profile" "$file"
FAIL=backup run 74 restore "$id" --yes
[ ! -e "$HOME/.bashrc" ] && [ ! -e "$pending" ] && [ ! -e "$tx/writer.lock" ] || exit 1
FAIL=before run 73 restore "$id" --yes
[ -d "$pending" ] && [ ! -e "$tx/writer.lock" ] || exit 1
test "$(stat -c %a "$pending/plan.json")" = 600
grep -qx first "$HOME/.bashrc"
[ ! -e "$HOME/.profile" ] && [ ! -e "$file" ] || exit 1
before="$(snapshots)"
run 1 backup
run 1 module enable go
# Prevent any real activation, even if a guard regresses.
printf '#!%s\nexit 77\n' "$BASH" > "$work/bin/nh"
printf '#!%s\n' "$BASH" > "$work/bin/home-manager"
cat >> "$work/bin/home-manager" <<'STUB'
echo "2026-12-20 00:10 : id 2 -> $HOME/current (current)"
echo "2026-12-20 00:00 : id 1 -> $HOME/older"
STUB
chmod +x "$work/bin/nh" "$work/bin/home-manager"
run 1 switch
[[ "$out" = *未完成的恢复* ]]
run 1 rollback 1 --yes
[[ "$out" = *未完成的恢复* ]]
run 0 restore --list
[[ "$out" = *未完成* ]]
run 1 restore "$id" --yes
run 0 restore --resume --dry-run
[[ "$out" == *已完成*".bashrc"* && "$out" == *待补齐*".profile"* ]]
echo late > "$HOME/.profile"
run 1 restore --resume --yes
grep -qx late "$HOME/.profile"
rm "$HOME/.profile"
echo edited > "$HOME/.bashrc"
run 1 restore --resume --yes
grep -qx edited "$HOME/.bashrc"
echo first > "$HOME/.bashrc"
gen="$work/changed-gen"
mkdir -p "$XDG_STATE_HOME/home-manager/gcroots" "$gen/home-files"
ln -s "$gen" "$XDG_STATE_HOME/home-manager/gcroots/current-home"
run 1 restore --resume --yes
rm "$XDG_STATE_HOME/home-manager/gcroots/current-home"
safe_id="$(jq -er .safety "$pending/plan.json")"
safe="$state/snapshots/$safe_id/manifest.json"
cp "$safe" "$work/safe"
echo corrupt >> "$safe"
run 1 restore --resume --yes
cat "$work/safe" > "$safe"
cp "$pending/plan.json" "$work/plan"
echo 'invalid' >> "$pending/plan.json"
run 1 restore --resume --yes
cat "$work/plan" > "$pending/plan.json"
run 0 restore --resume --yes
cmp "$file" "$work/selection"
[ ! -e "$pending" ] && [ "$(snapshots)" = "$before" ] || exit 1
rm "$HOME/.profile"
FAIL=signal run 143 restore "$id" --yes
test -d "$pending"
test ! -e "$tx/writer.lock"
test ! -e "$HOME/.profile"
test -z "$(find "$HOME" -name '*.roam.*' -print)"
run 0 restore --resume --yes
grep -qx second "$HOME/.profile"
rm "$HOME/.profile"
FAIL=after run 73 restore "$id" --yes
grep -qx second "$HOME/.profile"
FAIL=archive run 1 restore --resume --yes
wrapper="$(find "$tx" -maxdepth 1 -type d -name 'restore-complete.*' -empty)"
test -d "$wrapper" && test -d "$pending"
test ! -e "$tx/writer.lock"
run 0 restore --resume --yes
test -f "$wrapper/record/plan.json"
[ ! -e "$pending" ]
rm "$HOME/.profile"
FAIL=before run 73 restore "$id" --yes
run 0 restore --cancel --dry-run
[ -d "$pending" ]
FAIL=archive run 1 restore --cancel --yes
wrapper="$(find "$tx" -maxdepth 1 -type d -name 'restore-cancelled.*' -empty)"
test -d "$wrapper" && test -f "$pending/plan.json"
test ! -e "$tx/writer.lock"
run 0 restore --cancel --yes
test -f "$wrapper/record/plan.json"
[ ! -e "$pending" ] && [ ! -e "$HOME/.profile" ] || exit 1
run 0 backup --verify
# Validate local selections from older backups before touching other files.
for bad in '{"host":"other","modules":[]}' '{"modules":["unknown"]}' '{"modules":[],"layout":"v9"}' '{"modules":[]}'; do
  echo "$bad" > "$file"
  run 0 backup
  bad_id="${out##*/}"
  cp "$work/selection" "$file"
  run 1 restore "$bad_id" --replace "$file" --yes
  cmp "$file" "$work/selection"
done
# An unmarked old selection can be recovered if the target is missing.
rm "$file"
run 0 restore "$bad_id" --yes
grep -Fxq '{"modules":[]}' "$file"
echo "roam-restore: $count passed, 0 failed"
