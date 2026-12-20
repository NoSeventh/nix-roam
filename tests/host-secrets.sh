#!/usr/bin/env bash
# Generated markers only. Nothing in this test requires a real credential,
# a network connection, an installer or an active Nix profile.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "host-secrets: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/state"
mkdir -p "$work/repo" "$HOME/.config/nix" "$HOME/.ssh" "$work/bin"
cd "$work/repo"
touch flake.nix flake.lock
echo '{}' >meta.json
# shellcheck source=/dev/null
source "$repo/packages/roam.sh"
# shellcheck source=/dev/null
source "$repo/bootstrap/nix.sh"
log() { :; }
count=0
canary="fixture$RANDOM$RANDOM$RANDOM"
NIX_CONF="$HOME/.config/nix/nix.conf"
GITHUB_TOKEN_CONF="$HOME/.config/nix/github-access-tokens.conf"
report="$work/output"
clean() {
  local rc=0
  grep -rFl "$canary" "$@" >/dev/null || rc=$?
  if [ "$rc" != 1 ]; then echo 'unexpected credential marker or unreadable output' >&2; exit 1; fi
  count=$((count+1))
}
umask 000
# The interactive path reads stdin. Exercise it with tracing inherited.
( set -x; read_github_token ) <<<"$canary" >"$report" 2>&1
clean "$report"
test "$(stat -c %a "$GITHUB_TOKEN_CONF")" = 600
grep -Fqx "access-tokens = github.com=$canary" "$GITHUB_TOKEN_CONF"
{
  read_github_token <<<''
  configure_github_token </dev/null
  configure_github_token </dev/null
} >>"$report" 2>&1
[ "$(grep -Fc '!include' "$NIX_CONF")" = 1 ]
test "$(stat -c %a "$NIX_CONF")" = 600
grep -Fqx "access-tokens = github.com=$canary" "$GITHUB_TOKEN_CONF"
clean "$report" "$NIX_CONF"
if read_github_token <<<"$canary invalid" >>"$report" 2>&1; then exit 1; fi
printf '#!%s\nexit 73\n' "$BASH" > "$work/bin/mv"
chmod +x "$work/bin/mv"
if PATH="$work/bin:$PATH" read_github_token <<<"new$canary" >>"$report" 2>&1; then exit 1; fi
grep -Fqx "access-tokens = github.com=$canary" "$GITHUB_TOKEN_CONF"
test -z "$(find "$HOME/.config/nix" -name 'github-access-tokens.conf.*' -print)"
clean "$report"
read_github_token <<<"new$canary" >>"$report" 2>&1
grep -Fqx "access-tokens = github.com=new$canary" "$GITHUB_TOKEN_CONF"
test "$(stat -c %a "$GITHUB_TOKEN_CONF")" = 600
clean "$report"

# Deliberately place fake credentials even in files that normally are saved.
printf 'export GH_TOKEN=%s\n' "$canary" > "$HOME/.bashrc"
printf 'GITHUB_TOKEN=%s\n' "$canary" > "$HOME/.bash_login"
printf '%s\n' '-----BEGIN OPENSSH PRIVATE KEY-----' "$canary" '-----END OPENSSH PRIVATE KEY-----' > "$HOME/.ssh/config"
printf 'url = https://fixture:%s@example.invalid/repo\n' "$canary" > "$HOME/.gitconfig"
printf '//registry.example.invalid/:_authToken=%s\n' "$canary" > "$HOME/.zshrc"
printf 'password = %s\n' "$canary" > "$HOME/.profile"
printf 'access-tokens = github.com=%s\n' "$canary" >> "$NIX_CONF"
for name in .git-credentials .ssh/id_ed25519 .npmrc .pypirc; do echo "$canary" > "$HOME/$name"; done
# An unrelated, ordinary config must still be saved.
echo keep > "$HOME/.bash_profile"
cmd_backup --dry-run >"$report" 2>&1
cmd_backup >>"$report" 2>&1
cmd_backup --verify >>"$report" 2>&1
state="$(state_dir)"
clean "$report" "$state" .
jq -e '([.files[]|select(.type=="excluded")]|length)==7 and
  any(.files[]; .path==".bash_profile" and .type=="file")' "$state"/snapshots/*/manifest.json >/dev/null
emit() {
  cat "$HOME/.bashrc" "$HOME/.ssh/config" "$HOME/.gitconfig" "$HOME/.zshrc" "$HOME/.profile" "$NIX_CONF"
  echo 'ordinary diagnostic'
  return 43
}
rc=0
run_logged sample emit "$canary" >"$report" 2>&1 || rc=$?
test "$rc" = 43
grep -qx 'ordinary diagnostic' "$report"
grep -qx 'ordinary diagnostic' "$state"/sample-*.log
clean "$report" "$state"

# A path flake includes ignored files. Reject before calling even a stub Nix.
printf '#!%s\ntouch %q\nexit 97\n' "$BASH" "$work/called" > "$work/bin/nix"
chmod +x "$work/bin/nix"
mkdir -p private .git
host="$(standalone_target)"
for name in .env private/.env.local private/.git-credentials .npmrc .pypirc .netrc private/id_rsa \
  id_ed25519 private/github-access-tokens.conf private/key.pem .git/config "local.$host.json"; do
  printf 'password = %s\n' "$canary" > "$name"
  if PATH="$work/bin:$PATH" bash "$repo/packages/roam.sh" check > "$report" 2>&1; then exit 1; fi
  test ! -e "$work/called"
  clean "$report"
  unlink "$name"
done
# Git and path flakes have different inclusion rules. Test the real index
# in a throwaway checkout with no global ignore file or external hooks.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
git init -q
cp "$repo/.gitignore" .
for name in .env private/.env.local .git-credentials .npmrc .pypirc .netrc id_rsa id_ed25519 \
  private/github-access-tokens.conf private/key.pem; do
  printf '%s\n' "$canary" > "$name"
done
git add .
git ls-files --error-unmatch flake.nix >/dev/null
rc=0
git grep -q --cached -F "$canary" || rc=$?
test "$rc" = 1
count=$((count+1))
echo "host-secrets: $count passed, 0 failed"
