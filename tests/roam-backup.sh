#!/usr/bin/env bash
# All commands run in child processes with a disposable HOME and repository.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-backup: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/state"
state="$XDG_STATE_HOME/nix-roam"
mkdir -p "$HOME/.config/nix" "$HOME/.ssh" "$HOME/.config/fish" "$work/repo"
cd "$work/repo"
cp "$repo/flake.lock" "$repo/meta.json" .
touch flake.nix
cli="$repo/packages/roam.sh"
host="$(uname -m)-linux"
if [ "$host" = arm64-linux ]; then host=aarch64-linux; fi
local_file="local.$host.json"
echo '{"modules":["mnt"]}' > "$local_file"
printf '# original\n' > "$HOME/.bashrc"
chmod 644 "$HOME/.bashrc"
ln -s missing "$HOME/.profile"
echo 'export GH_TOKEN=secret-fixture' > "$HOME/.bash_login"
printf '%s\n' '# Home Manager session variables (appended by nix-roam; safe to remove)' >"$HOME/.zshrc"
printf '%s\n' '# >>> nix-roam session >>>' 'shell' '# <<< nix-roam session <<<' > "$HOME/.config/fish/config.fish"
printf 'secret-fixture\n' > "$HOME/.ssh/id_ed25519"
printf 'access-tokens = github.com=secret-fixture\n' > "$HOME/.config/nix/github-access-tokens.conf"
cp "$HOME/.config/nix/github-access-tokens.conf" "$HOME/.config/nix/nix.conf"
ln -s "$HOME/.ssh/id_ed25519" "$HOME/.ssh/config"
count=0
run() {
  local expected="$1" rc=0
  shift
  result="$(bash "$cli" backup "$@" 2>&1)" || rc=$?
  if [ "$rc" != "$expected" ]; then echo "unexpected rc $rc ($*): $result" >&2; exit 1; fi
  [[ "$result" != *secret-fixture* ]]
  count=$((count + 1))
}
run 0 --dry-run
[[ "$result" == *excluded* ]]
run 0 --list
run 1 --verify
run 1 --adopt
run 1 --list --adopt
run 1 --unknown
[ ! -e "$state" ]
run 0
[ ! -e "$state/baseline" ]
[ ! -e "$state/installation.json" ]
run 0 --list
id="${result%%$'\t'*}"
snap="$state/snapshots/$id"
manifest="$snap/manifest.json"
jq -e --arg file "$local_file" '
  .version==1 and .kind=="snapshot" and .purpose=="manual" and
  any(.files[]; .path==".bashrc" and .mode=="644") and
  any(.files[]; .path==".profile" and .type=="link") and
  any(.files[]; .path==".bash_profile" and .type=="absent") and
  any(.files[]; .loader=="marked") and any(.files[]; .loader=="legacy") and
  any(.files[]; .path==$file) and any(.files[]; .path=="flake.lock")' "$manifest" >/dev/null
blob="$snap/files/$(jq -r '.files[]|select(.path==".bashrc")|.blob' "$manifest")"
cmp "$HOME/.bashrc" "$blob"
[ "$(stat -c %a "$blob")" = 600 ]
[ "$(stat -c %a "$snap")" = 700 ]
[ "$(cat "$snap/files/$(jq -r '.files[]|select(.path==".profile")|.blob' "$manifest")")" = missing ]
run 0 --verify "$id"
run 0
run 0 --list
[ "$(printf '%s\n' "$result" | wc -l)" = 2 ]
run 1 --verify ../escape
run 1 --verify missing
mv "$blob" "$work/blob"
ln -s "$work/blob" "$blob"
run 1 --verify
rm "$blob"
cp "$work/blob" "$blob"
echo changed > "$blob"
run 1 --verify
mv "$work/blob" "$blob"
chmod 644 "$blob"
run 1 --verify
chmod 600 "$blob"
cp "$manifest" "$work/original"
cp "$snap/manifest.sha256" "$work/digest"
echo '{}' >> "$manifest"
run 1 --verify
jq '.files[0].path="../outside"' "$work/original" > "$manifest"
sha256sum < "$manifest" | cut -d' ' -f1 > "$snap/manifest.sha256"
run 1 --verify
mv "$work/original" "$manifest"
mv "$work/digest" "$snap/manifest.sha256"
run 0 --verify
mkdir "$state/transactions/writer.lock"
run 1
rmdir "$state/transactions/writer.lock"

gen="$work/generation"
mkdir -p "$gen/home-path/bin" "$gen/home-files/.config/editor" "$XDG_STATE_HOME/home-manager/gcroots" "$state/backups"
ln -s "$BASH" "$gen/home-path/bin/roam"
ln -s "$gen" "$XDG_STATE_HOME/home-manager/gcroots/current-home"
touch "$gen/home-files/.config/editor/init"
cp "$local_file" "$state/backups/$local_file.ABC234"
cp "$HOME/.bashrc" "$HOME/.bashrc.bak-20260102-030405"
echo history > "$HOME/.bash_profile.backup"
run 0 --adopt --dry-run
[[ "$result" == *candidate* && "$result" == *migration* ]]
[ ! -e "$state/installation.json" ]
run 0 --adopt
[ ! -e "$state/baseline" ]
ref="$(jq -er 'select(.origin=="adopted" and .previousGeneration==null)|.reference' "$state/installation.json")"
jq -e '([.files[]|select(.scope=="candidate")]|length)==2 and
  any(.files[]; .scope=="migration") and any(.files[]; .scope=="managed" and .path==".config/editor/init")' \
  "$state/snapshots/$ref/manifest.json" >/dev/null
run 0 --adopt
run 0 --list
[ "$(printf '%s\n' "$result" | wc -l)" = 3 ]
if grep -rFq secret-fixture "$state"; then exit 1; fi
cmp "$HOME/.bashrc" "$HOME/.bashrc.bak-20260102-030405"
cmp "$local_file" "$state/backups/$local_file.ABC234"
cd "$HOME"
run 0 --list
run 0 --verify
run 1
echo "roam-backup: $count passed, 0 failed"
