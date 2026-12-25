#!/usr/bin/env bash
# A disposable store and profile. Production has no test-only store override.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
# shellcheck source=/dev/null
source "$repo/tests/fixture-helpers.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-uninstall: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/state"
state="$XDG_STATE_HOME/nix-roam"
tx="$state/transactions"
pending="$tx/uninstall.pending"
current="$XDG_STATE_HOME/home-manager/gcroots/current-home"
profiles="$XDG_STATE_HOME/nix/profiles"
store="$work/store"
prefix="$store/01234567890123456789012345678901-home-manager"
gen="$prefix-generation"
pkg="$prefix-path"
tree="$prefix-files"
mkdir -p "$HOME/.config/test" "$HOME/.config/fish" "$pkg/bin" "$gen" "$tree/.config/test" \
  "$profiles/other" "${current%/*}" "$work/tools"
fixture_init_repo "$repo" "$work/repo" --stub-flake --current-user --home "$HOME"
cd "$work/repo"
cli="$repo/packages/roam.sh"
export ROAM_LIB_DIR="$work/lib"
fixture_copy_roam_lib "$repo" "$ROAM_LIB_DIR" --non-root --store "$store" --host-path "$work/tools"
ln -s "$BASH" "$work/tools/bash"
ln -s "$(command -v env)" "$work/tools/env"
ln -s "$BASH" "$pkg/bin/roam"
ln -s "$pkg" "$gen/home-path"
ln -s "$tree" "$gen/home-files"
touch "$gen/nix-roam-scenarios-v1" "$gen/activate" "$tree/.bashrc" "$tree/.profile" "$tree/.config/test/file"
chmod +x "$gen/activate"
echo original > "$HOME/.bashrc"
echo git > "$HOME/.gitconfig"
echo editor > "$HOME/.config/test/file"
echo private > "$HOME/unrelated"
echo '#before' > "$HOME/.zshrc"
fixture_stub "$pkg/bin/findmnt" <<'STUB'
[ "$*" = '-rn --nocanonicalize --output TARGET' ] || exit 1
echo /
if [ "${FAIL:-}" = mounted ]; then echo "$HOME/mnt/juno"; fi
STUB
fixture_stub "$pkg/bin/nix" <<'STUB'
if [ "$*" = --version ]; then exit 0; fi
[ "$*" = "--extra-experimental-features nix-command flakes profile remove --offline --profile $XDG_STATE_HOME/nix/profiles/profile home-manager-path" ] || exit 83
echo remove >> "$HOME/trace"
if [ "${FAIL:-}" = before ]; then
  echo ready >&7
  read -r -t 20 _ <&8 || exit 90
  exit 72
fi
file="$HOME/.nix-profile/manifest.json"
jq 'del(.elements."home-manager-path")' "$file" > "$file.new"
mv "$file.new" "$file"
if [ "${FAIL:-}" = after ]; then exit 73; fi
STUB
export REAL_MV
REAL_MV="$(command -v mv)"
fixture_stub "$pkg/bin/mv" <<'STUB'
if [ "${FAIL:-}" = snapshot ] && [[ "${!#}" = */snapshots/* ]]; then exit 75; fi
if [ "${FAIL:-}" = archive ] && [[ "${!#}" = */uninstall-complete.*/record ]]; then exit 76; fi
exec "$REAL_MV" "$@"
STUB
export REAL_UNLINK
REAL_UNLINK="$(command -v unlink)"
fixture_stub "$pkg/bin/unlink" <<'STUB'
"$REAL_UNLINK" "$@" || exit 1
if [ "${FAIL:-}" = link ] && [ "${!#}" = "$HOME/.bashrc" ]; then exit 74; fi
STUB
count=0
run() {
  local rc=0 expected="$1" out
  shift
  out="$(bash "$cli" uninstall "$@" </dev/null 2>&1)" || rc=$?
  if [ "$rc" != "$expected" ]; then printf 'expected %s got %s (%s)\n%s\n' "$expected" "$rc" "$*" "$out" >&2; exit 1; fi
  count=$((count+1))
}
run 0 --help
run 1 --force
run 1 --resume --yes
run 1 --yes
test ! -e "$state"
(
  # shellcheck source=/dev/null
  source "$cli"
  life_init "$(standalone_target)"
  life_lock
  life_before_install
  cp -a "$tx/initial" "$work/raw"
  backup_finish_initial "$gen"
  backup_after_install "$gen"
) >/dev/null
# A legacy run could already have activated before discovering leftover
# raw files. Test a partial release against that installed baseline.
cp -a "$work/raw" "$tx/initial"
rm "$tx/initial/files/0"
finish_capture() (
  # shellcheck source=/dev/null
  source "$cli"
  life_init "$(standalone_target)"
  life_lock
  life_before_install
  backup_finish_initial "$gen"
)
bash "$cli" doctor --safety > "$work/diagnosis"
grep -q '初始暂存待收尾' "$work/diagnosis"
bash "$cli" backup --verify >/dev/null 2>&1
test -f "$tx/initial/index"
cp "$state/installation.json" "$work/record"
jq '.manifestSha256="invalid"' "$work/record" > "$state/installation.json"
if finish_capture >/dev/null 2>&1; then exit 1; fi
cp "$work/record" "$state/installation.json"
ln -s "$HOME/.bashrc" "$tx/initial/files/0"
if finish_capture >/dev/null 2>&1; then exit 1; fi
test -L "$tx/initial/files/0"
rm "$tx/initial/files/0"
cp "$tx/initial/index" "$work/index"
echo altered >> "$tx/initial/index"
if finish_capture >/dev/null 2>&1; then exit 1; fi
cp "$work/index" "$tx/initial/index"
finish_capture
test ! -e "$tx/initial"
grep -qx original "$HOME/.bashrc"
mkdir -m 700 "$tx/initial"
finish_capture
test ! -e "$tx/initial"
count=$((count+1))
ln -s "$gen" "$profiles/home-manager-4-link"
ln -s home-manager-4-link "$profiles/home-manager"
ln -s "$gen" "$current"
ln -s other "$profiles/profile"
ln -s "$profiles/profile" "$HOME/.nix-profile"
profile="$HOME/.nix-profile/manifest.json"
jq -n --arg pkg "$pkg" '{version:3,elements:{"home-manager-path":{active:true,storePaths:[$pkg]},nix:{active:true,storePaths:["keep"]}}}' > "$work/good"
echo '{"version":3,"elements":{}}' > "$profile"
rm "$HOME/.bashrc" "$HOME/.gitconfig" "$HOME/.config/test/file"
ln -s "$tree/.bashrc" "$HOME/.bashrc"
ln -s "$tree/.config/test/file" "$HOME/.config/test/file"
ln -s "$HOME/unrelated" "$HOME/.profile"
cat >> "$HOME/.zshrc" <<'RC'

# >>> nix-roam session >>>
if [ -f "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then
  . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
fi
# <<< nix-roam session <<<
RC
printf '#after' >> "$HOME/.zshrc"
printf '# >>> nix-roam session >>>\nuser edit\n# <<< nix-roam session <<<\n' > "$HOME/.config/fish/config.fish"
run 1 --yes
cp "$work/good" "$profile"
# Different profiles can point at the very same store object.
ln -s other "$profiles/another"
ln -sfn "$profiles/another" "$HOME/.nix-profile"
run 1 --yes
ln -sfn "$profiles/profile" "$HOME/.nix-profile"
FAIL=mounted run 1 --yes
mv "$profiles/home-manager" "$work/ptr"
run 1 --yes
mv "$work/ptr" "$profiles/home-manager"
mv "$gen/nix-roam-scenarios-v1" "$work/marker"
run 1 --yes
mv "$work/marker" "$gen/nix-roam-scenarios-v1"
mv "$HOME/.config/test" "$work/test"
ln -s "$work/test" "$HOME/.config/test"
run 1 --yes
rm "$HOME/.config/test"
mv "$work/test" "$HOME/.config/test"
mkdir "$tx/restore.pending"
run 1 --yes
rmdir "$tx/restore.pending"
mkdir "$tx/writer.lock"
run 1 --yes
rmdir "$tx/writer.lock"
cp "$state/installation.json" "$work/record"
jq '.previousGeneration="/tmp/foreign"' "$work/record" > "$state/installation.json"
run 1 --yes
cp "$work/record" "$state/installation.json"
cp "$state/baseline/files/0" "$work/orig"
echo tampered > "$state/baseline/files/0"
run 1 --yes
cp "$work/orig" "$state/baseline/files/0"
run 0 --dry-run
run 0
test ! -e "$HOME/trace"
test ! -e "$state/snapshots"
# A verified prior HM installation is a separate decision. Never execute it.
manifest="$state/baseline/manifest.json"
cp "$manifest" "$work/base"
mkdir "$work/former"
printf '#!%s\ntouch %q\n' "$BASH" "$HOME/ran" > "$work/former/activate"
chmod +x "$work/former/activate"
ln -s "$work/former" "$profiles/home-manager-3-link"
jq --arg prev "$work/former" '.generation=$prev' "$work/base" > "$manifest"
fixture_write_sha256 "$manifest" "$state/baseline/manifest.sha256"
jq --arg prev "$work/former" --arg hash "$(cat "$state/baseline/manifest.sha256")" \
  '.previousGeneration=$prev | .manifestSha256=$hash' "$work/record" > "$state/installation.json"
if bash "$cli" uninstall --yes > "$work/report" 2>&1; then exit 1; fi
grep -q 'roam rollback 3' "$work/report"
test ! -e "$HOME/ran"
count=$((count+1))
cp "$work/base" "$manifest"
fixture_write_sha256 "$manifest" "$state/baseline/manifest.sha256"
cp "$work/record" "$state/installation.json"
test -L "$HOME/.bashrc"
FAIL=snapshot run 75 --yes
test ! -e "$HOME/trace"
test ! -e "$pending"
test -L "$HOME/.bashrc"
for program in nix-collect-garbage sshfs findmnt nix; do
  fixture_stub "$work/tools/$program" <<'STUB'
exit 97
STUB
done
# Pause the real command just before the simulated profile removal.
mkfifo "$work/ready" "$work/release"
exec 7<>"$work/ready" 8<>"$work/release"
FAIL=before bash "$cli" uninstall --yes > "$work/first" 2>&1 &
writer=$!
read -r -t 15 _ <&7
test -d "$tx/writer.lock"
for action in 'gc --all' 'mnt start'; do
  read -r -a args <<< "$action"
  if PATH="$work/tools:$PATH" bash "$cli" "${args[@]}" >"$work/error" 2>&1; then exit 1; fi
  grep -q '写入锁已存在' "$work/error"
  count=$((count+1))
done
echo continue >&8
rc=0
wait "$writer" || rc=$?
test "$rc" = 72
count=$((count+1))
test ! -d "$tx/writer.lock"
test -L "$current"
test -L "$HOME/.bashrc"
test -d "$pending"
for action in 'gc --all' 'mnt start'; do
  read -r -a args <<< "$action"
  if PATH="$work/tools:$PATH" bash "$cli" "${args[@]}" >"$work/error" 2>&1; then exit 1; fi
  grep -q '卸载尚未完成' "$work/error"
  count=$((count+1))
done
run 1 --yes
for action in 'backup' 'restore baseline --yes' 'restore --cancel --yes' 'module init' 'update --all'; do
  read -r -a args <<< "$action"
  if PATH="$work/tools:$PATH" bash "$cli" "${args[@]}" >/dev/null 2>&1; then exit 1; fi
  count=$((count+1))
done
cp "$pending/plan.json" "$work/plan"
echo invalid > "$pending/plan.json"
run 1 --resume --yes
cp "$work/plan" "$pending/plan.json"
safety="$(jq -r .safety "$work/plan")"
safe="$state/snapshots/$safety/manifest.json"
cp "$safe" "$work/snapshot"
echo invalid > "$safe"
run 1 --resume --yes
cp "$work/snapshot" "$safe"
run 0 --resume --dry-run
jq '.elements.nix.storePaths=["changed"]' "$work/good" > "$profile"
run 1 --resume --yes
cp "$work/good" "$profile"
FAIL=after run 73 --resume --yes
test -L "$current"
test -L "$HOME/.bashrc"
FAIL="link" run 74 --resume --yes
test ! -L "$current"
test ! -L "$HOME/.bashrc"
echo user > "$HOME/.gitconfig"
run 0 --resume --yes
grep -qx original "$HOME/.bashrc"
grep -qx user "$HOME/.gitconfig"
grep -qx editor "$HOME/.config/test/file"
test -L "$HOME/.profile"
grep -qx private "$HOME/unrelated"
printf '#before\n#after' | cmp - "$HOME/.zshrc"
grep -qx 'user edit' "$HOME/.config/fish/config.fish"
test -L "$profiles/home-manager-4-link"
test ! -e "$pending"
test -d "$tx/uninstalled"
test "$(wc -l < "$HOME/trace")" = 2
jq -e '.elements=={nix:{active:true,storePaths:["keep"]}}' "$profile" >/dev/null
run 0 --yes
bash "$cli" backup --verify >/dev/null
test "$(bash "$cli" backup --list | wc -l)" = 2
# Stop just before publishing the previous installation's archive. The
# baseline and installation record have already moved into the receipt.
retry_install() (
  # shellcheck source=/dev/null
  source "$cli"
  life_init "$(standalone_target)"
  life_lock
  life_before_install
)
cp "$state/baseline/manifest.json" "$work/manifest"
rc=0
PATH="$pkg/bin:$PATH" FAIL=archive retry_install >"$work/retry" 2>&1 || rc=$?
test "$rc" = 1
test ! -e "$tx/writer.lock"
cmp "$tx/uninstalled/baseline/manifest.json" "$work/manifest"
test -f "$tx/uninstalled/installation.json"
set -- "$tx"/uninstall-complete.*
test "$#" = 1 && test -d "$1"
wrapper="$1"
bash "$cli" doctor --safety > "$work/diagnosis"
grep -q '重装归档未完成' "$work/diagnosis"
retry_install >/dev/null
test ! -e "$tx/uninstalled"
cmp "$wrapper/record/baseline/manifest.json" "$work/manifest"
test -f "$wrapper/record/installation.json"
test -f "$tx/initial/complete"
grep -qx user "$HOME/.gitconfig"
# Verify B1 .bashrc loader bytes match session-loader.bash exactly.
(
  # shellcheck source=/dev/null
  source "$cli"
  export HOME="$work/b1home"
  mkdir -p "$HOME"
  printf '# native\n' > "$HOME/.bashrc"
  bash "$repo/home/session-loader.bash" bash >/dev/null
  printf '# after\n' >> "$HOME/.bashrc"
  uninstall_strip .bashrc > "$work/b1.stripped"
  printf '# native\n# after\n' | cmp - "$work/b1.stripped"
  # shellcheck disable=SC2016
  printf '# custom\n. "$HOME/.config/nix-roam/bashrc"\n' > "$HOME/.bashrc"
  if uninstall_strip .bashrc >/dev/null 2>&1; then exit 1; fi
  printf '# native\n' > "$HOME/.bashrc"
  bash "$repo/home/session-loader.bash" bash >/dev/null
  # shellcheck disable=SC2016
  printf '\n# >>> nix-roam session >>>\n. "$HOME/.config/nix-roam/bashrc"\n# <<< nix-roam session <<<\n' >> "$HOME/.bashrc"
  if uninstall_strip .bashrc >/dev/null 2>&1; then exit 1; fi
)
count=$((count+1))
echo "roam-uninstall: $count passed, 0 failed"
