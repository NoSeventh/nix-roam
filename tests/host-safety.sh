#!/usr/bin/env bash
# Offline safety checks, no actual installer, store or root access.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "host-safety: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/state"
mkdir -p "$HOME" "$work/repo" "$work/other"
cd "$work/repo"
cp "$repo/flake.lock" .
jq --arg name "$(id -un)" '.username=$name' "$repo/meta.json" > meta.json
touch flake.nix
state="$XDG_STATE_HOME/nix-roam"
count=0
reject() {
  if bash "$repo/packages/roam.sh" backup "$@" >"$work/report" 2>&1; then
    echo 'unexpected success' >&2
    exit 1
  fi
  count=$((count+1))
}
XDG_STATE_HOME="$PWD" reject
[ ! -e nix-roam ]
XDG_STATE_HOME="$work/other/../state" reject
ln -s "$work/other" "$XDG_STATE_HOME"
reject
[ ! -e "$work/other/nix-roam" ]
rm "$XDG_STATE_HOME"
mkdir "$XDG_STATE_HOME"
ln -s "$work/other" "$state"
reject
rm "$state"
mkdir -m 700 "$state"
for leaf in installation.json baseline snapshots transactions; do
  ln -s "$work/other" "$state/$leaf"
  reject
  rm "$state/$leaf"
done
[ -z "$(ls -A "$work/other")" ]
chmod 777 "$state"
reject
chmod 700 "$state"
ln -s "$work/other" "$HOME/.ssh"
reject --dry-run
rm "$HOME/.ssh"
mkfifo "$HOME/.bashrc"
reject
[ ! -e "$state/transactions/writer.lock" ]
rm "$HOME/.bashrc"

# Even a rewritten digest must not make an arbitrary home path writable.
cli="$repo/packages/roam.sh"
echo shell > "$HOME/.bashrc"
mkdir "$HOME/.ssh"
echo original > "$HOME/.ssh/config"
bash "$cli" backup >/dev/null
snap="$(bash "$cli" backup --list | cut -f1)"
dir="$state/snapshots/$snap"
manifest="$dir/manifest.json"
cp "$manifest" "$work/pristine"
rm "$HOME/.bashrc" "$HOME/.ssh/config"
reject_restore() {
  if bash "$cli" restore "$snap" --yes "$@" > "$work/report" 2>&1; then
    echo "unexpected restore success: $*" >&2
    exit 1
  fi
  test ! -e "$state/transactions/restore.pending"
  test ! -e "$HOME/.ssh/config"
  test ! -e "$HOME/.ssh/authorized_keys"
  count=$((count+1))
}
for mutation in '.uid += 1' '.home = "/another"' '.host = "other"' \
  '.files[0].path="../outside"' '.files[0].path=".ssh/authorized_keys"' \
  '.files[0].mode="4755"' '.files[0].scope="repo"' '.files[0].blob=500'; do
  jq "$mutation" "$work/pristine" > "$manifest"
  sha256sum < "$manifest" | cut -d' ' -f1 > "$dir/manifest.sha256"
  reject_restore
  test ! -e "$HOME/.bashrc"
done
cat "$work/pristine" > "$manifest"
sha256sum < "$manifest" | cut -d' ' -f1 > "$dir/manifest.sha256"
mv "$dir/files/0" "$work/blob"
ln -s "$work/blob" "$dir/files/0"
reject_restore
rm "$dir/files/0"
mv "$work/blob" "$dir/files/0"
rmdir "$HOME/.ssh"
ln -s "$work/other" "$HOME/.ssh"
reject_restore
test ! -e "$work/other/config"
rm "$HOME/.ssh"
echo untouched > "$work/other/file"
ln -s "$work/other/file" "$HOME/.bashrc"
reject_restore --replace .bashrc
test -L "$HOME/.bashrc"
rm "$HOME/.bashrc"
ln "$work/other/file" "$HOME/.bashrc"
reject_restore --replace .bashrc
grep -qx untouched "$work/other/file"
rm "$HOME/.bashrc"
echo 'export GH_TOKEN=do-not-log' > "$HOME/.bashrc"
reject_restore --replace .bashrc
if grep -q do-not-log "$work/report"; then exit 1; fi
rm "$HOME/.bashrc"
# Still managed even when the corresponding user link has been removed.
gen="$work/generation"
mkdir -p "$gen/home-files" "$XDG_STATE_HOME/home-manager/gcroots"
touch "$gen/home-files/.bashrc"
ln -s "$gen" "$XDG_STATE_HOME/home-manager/gcroots/current-home"
reject_restore --replace .bashrc
test ! -e "$HOME/.bashrc"
rm "$XDG_STATE_HOME/home-manager/gcroots/current-home"
mkdir "$state/transactions/writer.lock"
reject_restore
rmdir "$state/transactions/writer.lock"
[ "$(bash "$cli" backup --list | wc -l)" = 1 ]

# Early staging needs no jq and must never replace an interrupted baseline.
# shellcheck source=/dev/null
source "$repo/packages/roam/lifecycle.sh"
if (life_init invalid-host) 2>/dev/null; then exit 1; fi
count=$((count+1))
life_init x86_64-linux
echo before > "$HOME/.bashrc"
life_before_install
echo after > "$HOME/.bashrc"
life_before_install
grep -qx before "$state/transactions/initial/files/0"
echo corrupt >> "$state/transactions/initial/files/0"
if (life_before_install) 2>/dev/null; then exit 1; fi
count=$((count+1))
echo before > "$state/transactions/initial/files/0"
echo corrupt >> "$state/transactions/initial/index"
if (life_before_install) 2>/dev/null; then exit 1; fi
count=$((count+1))
grep -qx after "$HOME/.bashrc"
[ ! -e "$state/baseline" ]
echo "host-safety: $count passed, 0 failed"
