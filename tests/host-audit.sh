#!/usr/bin/env bash
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "host-audit: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/home/.state" LC_ALL=C
# shellcheck source=/dev/null
source "$repo/tests/file-audit.sh"
root="$XDG_STATE_HOME/nix-roam"
mkdir -p "$HOME"/{.gnupg,.config/unrelated,.ssh,.local/bin,Documents,Projects,checkout/modules} "$root"
chmod 700 "$root"
cd "$HOME/checkout"
cp "$repo"/flake.{nix,lock} .
cp "$repo/modules/registry.json" modules/
jq --arg user "$(id -un)" --arg home "$HOME" '.username=$user|.homeDirectory=$home' "$repo/meta.json" > meta.json
host="$(uname -m)-linux"
if [ "$host" = arm64-linux ]; then host=aarch64-linux; fi
file="local.$host.json"
echo '{"modules":[]}' > "$file"
for name in .gnupg/key .config/unrelated/options .ssh/known_hosts .ssh/authorized_keys .local/bin/tool \
  .npmrc .pypirc 'Documents/中文 文档' Projects/file .bashrc; do
  echo original > "$HOME/$name"
done
ln -s missing "$HOME/Projects/link"
mkfifo "$HOME/Projects/fifo"
count=0
# Make sure a broken manifest implementation cannot silently pass every case.
for change in bytes mode target hardlink deletion addition; do
  audit_begin "$work"
  case "$change" in
    bytes) echo different > "$HOME/Projects/file" ;;
    mode) chmod 400 "$HOME/Projects/file" ;;
    target) ln -sfn other "$HOME/Projects/link" ;;
    hardlink) ln "$HOME/Projects/file" "$work/alias" ;;
    deletion) unlink "$HOME/Documents/中文 文档" ;;
    addition) touch "$HOME/added" ;;
  esac
  if audit_end "$change" 2>"$work/err"; then exit 1; fi
  grep -q 'unexpected change' "$work/err"
  count=$((count+1))
done
cli() { bash "$repo/packages/roam.sh" "$@" > "$work/report"; }
readonly_case() {
  audit_begin "$work"
  cli "$@"
  audit_end "$*"
  count=$((count+1))
}
readonly_case info
readonly_case doctor --path bash
readonly_case prune --list
readonly_case prune --dry-run
readonly_case doctor --safety
readonly_case backup --dry-run
readonly_case backup --list
readonly_case module migrate --dry-run
audit_begin "$work"
cli module enable rust
audit_end enable "checkout/$file" .state/nix-roam .state/nix-roam/transactions
count=$((count+1))
audit_begin "$work"
cli backup
audit_end backup .state/nix-roam .state/nix-roam/snapshots '.state/nix-roam/snapshots/*'
count=$((count+1))
cli backup --list
id="$(cut -f1 "$work/report")"
readonly_case backup --verify
readonly_case prune --snapshots --list
readonly_case prune --snapshots --dry-run
readonly_case prune --transactions --list
readonly_case prune --transactions --dry-run
readonly_case prune --migrations --list
readonly_case prune --migrations --dry-run
readonly_case prune --list
readonly_case doctor --safety
readonly_case restore --list
unlink "$HOME/.bashrc"
readonly_case restore "$id" --dry-run
audit_begin "$work"
cli restore "$id" --yes
audit_end restore .bashrc .state/nix-roam/snapshots '.state/nix-roam/snapshots/*' \
  .state/nix-roam/transactions '.state/nix-roam/transactions/restore-complete.*'
grep -qx original "$HOME/.bashrc"
count=$((count+1))
echo "host-audit: $count passed, 0 failed"
