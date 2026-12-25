#!/usr/bin/env bash
# Isolated path guards for state files, native rc files, and mount preparation.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "host-boundaries: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/中文 state"
mkdir "$HOME" "$work/other"
# shellcheck source=/dev/null
source "$repo/packages/roam.sh"
# shellcheck source=/dev/null
source "$repo/bootstrap/nix.sh"
log() { :; }
NIX_CONF="$HOME/.config/nix/nix.conf"
GITHUB_TOKEN_CONF="$HOME/.config/nix/github-access-tokens.conf"
count=0
deny() {
  if ("$@") >"$work/out" 2>&1; then echo "unexpected success: $1" >&2; exit 1; fi
  count=$((count+1))
}
eq() {
  [ "$1" = "$2" ] || { echo "mismatch: $1 vs $2" >&2; exit 1; }
  count=$((count+1))
}
for mask in 000 022 077; do
  umask "$mask"
  XDG_STATE_HOME="$work/中文 state/$mask"
  dir="$(state_dir)"
  first="$(life_new_log "$dir" doctor stamp)"
  second="$(life_new_log "$dir" doctor stamp)"
  [ "$first" != "$second" ]
  eq "$(stat -c %a "$dir")" 700
  eq "$(stat -c %a "$first")" 600
  eq "$(stat -c %a "$second")" 600
  life_mnt_file "$dir/mnt.log"
  eq "$(stat -c %a "$dir/mnt.log")" 600
done
echo keep > "$work/other/file"
ln -s "$work/other" "$work/linked"
deny life_new_log "$work/linked/sub" doctor now
test ! -e "$work/other/sub"
chmod 777 "$dir"
deny new_log doctor
chmod 700 "$dir"
chmod 600 "$work/other/file"
mkdir -p "$HOME/.config/nix" "$HOME/.config/fish"
for file in "$NIX_CONF" "$GITHUB_TOKEN_CONF" "$dir/mnt.lock" "$dir/mnt.log"; do
  if [ -f "$file" ]; then unlink "$file"; fi
  for kind in symlink dangling hardlink fifo directory; do
    case "$kind" in
      symlink) ln -s "$work/other/file" "$file" ;;
      dangling) ln -s "$work/missing" "$file" ;;
      hardlink) ln "$work/other/file" "$file" ;;
      fifo) mkfifo "$file" ;;
      directory) mkdir "$file" ;;
    esac
    case "$file" in
      "$NIX_CONF")
        if [ -L "$file" ]; then
          enable_flakes >/dev/null
          test -L "$file"
          count=$((count+1))
        else deny enable_flakes; fi ;;
      "$GITHUB_TOKEN_CONF") deny configure_github_token </dev/null ;;
      *) deny life_mnt_file "$file" ;;
    esac
    grep -qx keep "$work/other/file"
    test ! -e "$work/missing"
    if [ -d "$file" ]; then rmdir "$file"; else unlink "$file"; fi
  done
done
echo previous > "$GITHUB_TOKEN_CONF"
chmod 644 "$GITHUB_TOKEN_CONF"
deny configure_github_token </dev/null
unlink "$GITHUB_TOKEN_CONF"
if [ "$EUID" != 0 ]; then
  chmod 500 "$dir"
  deny new_log doctor
  chmod 700 "$dir"
  touch "$NIX_CONF"
  chmod 400 "$NIX_CONF"
  deny enable_flakes
  unlink "$NIX_CONF"
fi
rmdir "$HOME/.config/nix"
ln -s "$work/other" "$HOME/.config/nix"
deny enable_flakes
deny configure_github_token </dev/null
test ! -e "$work/other/nix.conf"
unlink "$HOME/.config/nix"
loader="$repo/home/session-loader.bash"
for kind in symlink hardlink fifo; do
  case "$kind" in
    symlink) ln -s "$work/other/file" "$HOME/.bashrc" ;;
    hardlink) ln "$work/other/file" "$HOME/.bashrc" ;;
    fifo) mkfifo "$HOME/.bashrc" ;;
  esac
  SHELL=/bin/zsh bash "$loader" bash 2>"$work/report"
  eq "$(cat "$work/other/file")" keep
  unlink "$HOME/.bashrc"
done
for _ in 1 2; do SHELL=/bin/zsh bash "$loader" bash >/dev/null; done
eq "$(grep -c '^# >>> nix-roam session >>>' "$HOME/.bashrc")" 1
eq "$(stat -c %a "$HOME/.bashrc")" 600
# shellcheck disable=SC2016
grep -qF '$HOME/.config/nix-roam/bashrc' "$HOME/.bashrc"
count=$((count+1))
printf '# native\n' > "$HOME/.bashrc"
chmod 644 "$HOME/.bashrc"
for _ in 1 2; do SHELL=/bin/bash bash "$loader" bash >/dev/null; done
eq "$(head -n 1 "$HOME/.bashrc")" '# native'
eq "$(grep -c '^# >>> nix-roam session >>>' "$HOME/.bashrc")" 1
eq "$(stat -c %a "$HOME/.bashrc")" 644
# shellcheck disable=SC2016
printf '# custom\n. "$HOME/.config/nix-roam/bashrc"\n' > "$HOME/.bashrc"
bash "$loader" bash >/dev/null
eq "$(grep -c '^# >>> nix-roam session >>>' "$HOME/.bashrc")" 0
count=$((count+1))
printf '# broken\n# >>> nix-roam session >>>\n' > "$HOME/.bashrc"
bash "$loader" bash >/dev/null
eq "$(grep -c '^# >>> nix-roam session >>>' "$HOME/.bashrc")" 1
unlink "$HOME/.bashrc"

for shell in zsh fish; do
  if [ "$shell" = fish ]; then file="$HOME/.config/fish/config.fish"; else file="$HOME/.zshrc"; fi
  SHELL=/bin/bash bash "$loader" "$shell"
  test ! -e "$file"
  for kind in symlink hardlink fifo; do
    case "$kind" in
      symlink) ln -s "$work/other/file" "$file" ;;
      hardlink) ln "$work/other/file" "$file" ;;
      fifo) mkfifo "$file" ;;
    esac
    SHELL="/bin/$shell" bash "$loader" "$shell" 2>"$work/report"
    eq "$(cat "$work/other/file")" keep
    unlink "$file"
  done
  for _ in 1 2; do SHELL="/bin/$shell" bash "$loader" "$shell" >/dev/null; done
  eq "$(grep -c '^# >>> nix-roam session >>>' "$file")" 1
  eq "$(stat -c %a "$file")" 600
  unlink "$file"
done
rmdir "$HOME/.config/fish"
ln -s "$work/other" "$HOME/.config/fish"
SHELL=/bin/fish bash "$loader" fish 2>"$work/report"
test ! -e "$work/other/config.fish"

# No real FUSE access. The mount table stub must run before any mkdir.
printf '#!%s\n' "$BASH" > "$work/findmnt"
cat >> "$work/findmnt" <<'STUB'
[ "$*" = '-rn --nocanonicalize --output TARGET' ] || exit 1
echo "${MOUNTED:-/}"
STUB
chmod +x "$work/findmnt"
point="$HOME/mnt/juno"
prepare() { bash "$repo/modules/mnt/prepare.bash" "$point" "$work/findmnt"; }
MOUNTED="$point" prepare
test ! -d "$HOME/mnt"
ln -s "$work/other" "$HOME/mnt"
prepare 2>"$work/report"
test ! -e "$work/other/juno"
unlink "$HOME/mnt"
prepare
eq "$(stat -c %a "$point")" 755
chmod 700 "$point"
prepare
eq "$(stat -c %a "$point")" 700
echo original > "$point/file"
prepare
eq "$(stat -c %a "$point")" 700
eq "$(cat "$point/file")" original
echo "host-boundaries: $count passed, 0 failed"
