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
cp "$repo/flake.lock" "$repo/meta.json" .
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
