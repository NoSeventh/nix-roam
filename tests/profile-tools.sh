#!/usr/bin/env bash
# Run in a checkout with only the built Home Manager commands available.
set -euo pipefail
export PATH="${1:?pass an activation package}/home-path/bin"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export HOME="$work" XDG_STATE_HOME="$work/state"
mkdir -p "$work/repo/modules"
cp meta.json flake.nix flake.lock "$work/repo/"
cp modules/registry.json "$work/repo/modules/"
cd "$work/repo"
for cmd in bash awk grep sed diff tar gzip xz zip unzip ssh ssh-keygen find xargs \
  findmnt mountpoint flock env mktemp mv; do
  test -x "$PATH/$cmd" || { echo "Missing profile tool $cmd" >&2; exit 1; }
done
for cmd in mount umount su; do test ! -e "$PATH/$cmd"; done
ssh -V
flock "$work/lock" true
findmnt --version
mountpoint --version
roam info
ln -s "$1/home-path" "$HOME/.nix-profile"
roam doctor --path bash ssh grep
roam doctor --safety
roam prune --list
roam prune --snapshots --dry-run
roam prune --logs --dry-run
test ! -e "$XDG_STATE_HOME/nix-roam"
NPM_CONFIG_PREFIX=project roam native bash -es <<'NATIVE'
  case "$PATH" in *"/nix/"*) exit 1 ;; esac
  test -z "${NPM_CONFIG_PREFIX-}"
  command -v bash
NATIVE
roam flake --all >/dev/null
file=local.x86_64-linux.json
echo '{"host":"x86_64-linux","layout":"scenarios-v1","modules":[]}' > "$file"
roam module enable rust --host x86_64-linux
jq -e '.modules == ["rust"]' "$file"
roam module disable rust --host x86_64-linux
jq -e '.modules == []' "$file"
