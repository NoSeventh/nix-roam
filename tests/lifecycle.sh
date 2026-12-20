#!/usr/bin/env bash
# Opt-in integration test. The only writable HOME and Nix store are disposable.
set -euo pipefail
for tool in bwrap nix git tar jq; do
  command -v "$tool" >/dev/null || { echo "lifecycle: missing $tool" >&2; exit 1; }
done
if [ -e /etc/NIXOS ] || [ "$EUID" = 0 ] || [[ "$HOME" != /home/* ]]; then
  echo 'lifecycle: requires a standalone Linux user under /home' >&2
  exit 1
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/nix-roam"
git archive HEAD | tar -xC "$work/nix-roam"
user="$(id -un)"
jq -e --arg user "$user" --arg home "$HOME" \
  '.username==$user and (.homeDirectory // ("/home/" + .username))==$home' \
  "$work/nix-roam/meta.json" >/dev/null || { echo 'lifecycle: account mismatch' >&2; exit 1; }
nixbin="$(dirname "$(readlink -f "$(command -v nix)")")"
[[ "$nixbin" = /nix/store/*/bin ]] || { echo 'lifecycle: requires Nix from the store' >&2; exit 1; }
bwrap --unshare-all --die-with-parent --ro-bind / / --dev /dev --proc /proc \
  --tmpfs /home --tmpfs /run --tmpfs /tmp --overlay-src /nix --tmp-overlay /nix \
  --bind "$work" "$HOME" --chdir "$HOME/nix-roam" --clearenv \
  --setenv HOME "$HOME" --setenv USER "$user" --setenv LOGNAME "$user" \
  --setenv PATH "$nixbin:/usr/bin:/bin" --setenv SHELL /bin/bash --setenv LANG C.UTF-8 \
  -- /bin/bash -eu <<'SANDBOX'
nix --extra-experimental-features 'nix-command flakes' profile add --offline "$(dirname "$(dirname "$(command -v nix)")")"
mkdir -p "$HOME/.config/fish" "$HOME/.config/nix" "$HOME/.ssh"
echo '#orig' > "$HOME/.bashrc"
echo '#zsh' > "$HOME/.zshrc"
echo '#fish' > "$HOME/.config/fish/config.fish"
echo '#old-nix' > "$HOME/.config/nix/nix.conf"
echo '#private-test' > "$HOME/.ssh/id_ed25519"
state="$HOME/.local/state/nix-roam"
bash bootstrap/bootstrap.sh --check
test ! -e "$state"
bash bootstrap/bootstrap.sh </dev/null
export PATH="$HOME/.nix-profile/bin:/usr/bin:/bin"
roam backup --verify
base="$state/baseline"
cp "$base/manifest.json" "$HOME/first"
idx=$(jq -er '.files[]|select(.path==".config/nix/nix.conf")|.blob' "$base/manifest.json")
grep -qx '#old-nix' "$base/files/$idx"
grep -qx '#orig' "$HOME"/.bashrc.bak-*
bash bootstrap/linux.sh </dev/null
cmp "$HOME/first" "$base/manifest.json"
for f in "$HOME/.zshrc" "$HOME/.config/fish/config.fish"; do
  test "$(grep -c '# >>> nix-roam session >>>' "$f")" = 1
  test "$(grep -c '# <<< nix-roam session <<<' "$f")" = 1
done
roam backup --dry-run
roam backup
roam switch
roam backup --adopt
cd "$HOME"
roam backup --list
roam backup --verify
if grep -rFq '#private-test' "$state"; then exit 1; fi
SANDBOX
echo 'lifecycle: PASS'
