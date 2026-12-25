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
legacy=''
if [ "${1:-}" = --legacy-generation ]; then
  legacy="${2:-}"
  [[ "$legacy" =~ ^/nix/store/[0-9a-z]{32}-home-manager-generation$ ]] &&
    [ -x "$legacy/activate" ] && [ -x "$legacy/home-path/bin/roam" ] || exit 2
  shift 2
fi
[ "$#" = 0 ] || { echo 'usage: bash tests/lifecycle.sh [--legacy-generation STORE_PATH]' >&2; exit 2; }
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
mkdir "$work/readonly"
sandbox() {
  local scenario="$1"
  mkdir "$work/$scenario"
  cp -R "$work/nix-roam" "$work/$scenario/"
  # Binding all of / also exposes hidden host SSHFS mounts in mountinfo.
  bwrap --unshare-all --die-with-parent --dev /dev --proc /proc \
    --ro-bind /etc /etc --ro-bind /usr /usr --ro-bind /bin /bin --ro-bind /sbin /sbin \
    --ro-bind-try /lib /lib --ro-bind-try /lib64 /lib64 --ro-bind /var /var \
    --tmpfs /home --tmpfs /run --tmpfs /tmp --overlay-src /nix --tmp-overlay /nix \
    --ro-bind "$work/readonly" /tmp/readonly --size 1048576 --tmpfs /tmp/limited --size 1048576 --tmpfs /tmp/target \
    --bind "$work/$scenario" "$HOME" --chdir "$HOME/nix-roam" --clearenv \
    --setenv HOME "$HOME" --setenv USER "$user" --setenv LOGNAME "$user" \
    --setenv PATH "$nixbin:/usr/bin:/bin" --setenv SHELL /bin/bash --setenv LANG C.UTF-8 \
    -- /bin/bash -eu -s -- "$scenario" "$legacy" <<'SANDBOX'
set -o pipefail
arch="$(uname -m)-linux"
if [ "$arch" = arm64-linux ]; then arch=aarch64-linux; fi
state="$HOME/.local/state/nix-roam"
source tests/lifecycle-cases.sh
nix --extra-experimental-features 'nix-command flakes' profile add --offline "$(dirname "$(dirname "$(command -v nix)")")"
mkdir -p "$HOME/independent/share"
echo keep > "$HOME/independent/share/unrelated"
nixcmd() { nix --extra-experimental-features 'nix-command flakes' --option flake-registry '' --offline "$@"; }
nixcmd profile add "$(nixcmd store add-path "$HOME/independent")"
case "$1" in
  foreign) foreign_case; exit ;;
  legacy) legacy_case "$2"; exit ;;
  empty) empty_case; exit ;;
  storage)
    jq_pkg="$(nixcmd build --inputs-from . --no-link --print-out-paths "nixpkgs-stable#legacyPackages.$arch.jq^bin")"
    export PATH="$jq_pkg/bin:$PATH"
    storage_case
    exit ;;
esac
fixture_shells
mkdir -p "$HOME/.config/fish" "$HOME/.config/nix" "$HOME/.ssh"
echo '#orig' > "$HOME/.bashrc"
echo 'export FIXTURE_RC=zsh' > "$HOME/.zshrc"
echo 'set -gx FIXTURE_RC fish' > "$HOME/.config/fish/config.fish"
echo 'export PATH="$HOME/.nix-profile/bin:$PATH" FIXTURE_RC=bash' > "$HOME/.bash_profile"
mkdir -p "$HOME/.config/git"
for name in .profile .gitconfig .config/git/config .ssh/config; do
  echo "#original $name" > "$HOME/$name"
done
chmod 600 "$HOME/.ssh/config" "$HOME/.gitconfig"
chmod 640 "$HOME/.profile"
echo '#old-nix' > "$HOME/.config/nix/nix.conf"
echo '#private-test' > "$HOME/.ssh/id_ed25519"
# shellcheck source=/dev/null
source tests/file-audit.sh
# A fresh value cannot be present in the test sources themselves.
canary="roamfixture$RANDOM$RANDOM$RANDOM"
token="$HOME/.config/nix/github-access-tokens.conf"
(umask 077; printf 'access-tokens = github.com=%s\n' "$canary" > "$token")
mkdir -p "$HOME/.config/unrelated" "$HOME/.gnupg" "$HOME/Projects"
for file in .ssh/authorized_keys .ssh/known_hosts .git-credentials .npmrc .pypirc .gnupg/key .config/unrelated/file Projects/file; do
  echo "$canary" > "$HOME/$file"
done
# Keep the sandbox output separate from the audit tree. Never print a match.
assert_clean() {
  local rc=0
  grep -rFl -- "$canary" "$@" >/dev/null || rc=$?
  [ "$rc" = 1 ] || { echo 'sensitive fixture found or scan failed' >&2; exit 1; }
}
# Only these HM leaves and their parent directories may change. Build the
# list from the isolated generation, never by enumerating the host HOME.
generation_paths() {
  managed=()
  while IFS= read -r path; do
    managed+=("$path")
  done < <(find -H "$1/home-files" -mindepth 1 -printf '%P\n')
}
nix_paths=(.cache/nix '.cache/nix/*' '.local/state/nix/*' '.local/state/home-manager/*')
native_files >/tmp/native.before
login_snapshot >/tmp/login.before
audit_begin /tmp
bash bootstrap/bootstrap.sh --check
test ! -e "$state"
audit_end preflight
audit_begin /tmp
bash bootstrap/bootstrap.sh </dev/null > /tmp/install.log 2>&1 || { tail -20 /tmp/install.log; exit 1; }
export PATH="$HOME/.nix-profile/bin:/usr/bin:/bin"
g="$(readlink -f "$HOME/.local/state/home-manager/gcroots/current-home")"
generation_paths "$g"
audit_end bootstrap "${managed[@]}" "${nix_paths[@]}" . .local .local/state .local/state/home-manager .local/share .local/share/home-manager .local/share/home-manager/news-read-ids \
  .nix-defexpr .nix-defexpr/channels .nix-defexpr/channels_root \
  .local/state/nix-roam '.local/state/nix-roam/*' .bashrc .config/fish/config.fish .zshrc .config/nix/nix.conf.backup \
  '.profile.bak-*' '.gitconfig.bak-*' '.ssh/config.bak-*' .gitconfig .bash_profile.backup .config/git/config.backup
active_logins
src="$(nixcmd flake metadata --json path:./. | jq -er .path)"
[[ "$src" = /nix/store/* ]]
assert_clean "$src" "$state" /tmp/install.log "$g" "$g/home-files/.config/nix/nix.conf"
test "$(stat -c %a "$token")" = 600
# Use a short-lived, keyless local agent to create a real Unix socket.
# shellcheck disable=SC2016  # Expanded inside the isolated child.
ssh-agent -a /tmp/fixture.sock bash -ec '
  source packages/roam/lifecycle.sh
  test -S "$SSH_AUTH_SOCK"
  if (life_mnt_file "$SSH_AUTH_SOCK") 2>/dev/null; then exit 1; fi
  test -S "$SSH_AUTH_SOCK"
'

audit_begin /tmp
roam doctor --safety > /tmp/safety.log || { cat /tmp/safety.log; exit 1; }
audit_end safety
assert_clean /tmp/safety.log
grep -q "安装记录与首次基线匹配" /tmp/safety.log
grep -q "0 项失败 / 0 项提醒" /tmp/safety.log || { cat /tmp/safety.log; exit 1; }
audit_begin /tmp
roam doctor --offline >/tmp/doctor.log
audit_end doctor '.local/state/nix-roam/doctor-*.log' .cache/nix '.cache/nix/*'
roam backup --verify
base="$state/baseline"
cp "$base/manifest.json" "$HOME/first"
idx=$(jq -er '.files[]|select(.path==".config/nix/nix.conf")|.blob' "$base/manifest.json")
grep -qx '#old-nix' "$base/files/$idx"
test ! -L "$HOME/.bashrc"
test -L "$HOME/.config/nix-roam/bashrc"
grep -qx '#orig' "$HOME/.bashrc"
bash bootstrap/linux.sh </dev/null
cmp "$HOME/first" "$base/manifest.json"
for f in "$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.config/fish/config.fish"; do
  test "$(grep -c '# >>> nix-roam session >>>' "$f")" = 1
  test "$(grep -c '# <<< nix-roam session <<<' "$f")" = 1
done
# Exercise the installed command, not a sourced checkout library.
roam restore baseline --dry-run
if roam restore baseline --replace .profile --yes; then exit 1; fi
test -L "$HOME/.profile"
before="$(readlink "$HOME/.profile")"
file="local.$arch.json"
printf '{"host":"%s","layout":"scenarios-v1","modules":[]}\n' "$arch" > "$file"
echo '#recover' > "$HOME/.bash_login"
roam backup --dry-run
roam backup
# Exercise the installed command in a disposable HOME. Keep the real baseline,
# an independent snapshot, a current log and the SSHFS backend file unchanged.
old=doctor-20250102-030405.log
touch -d '120 days ago' "$state/$old" "$state/mnt.log"
audit_begin /tmp
roam prune --list
roam prune --logs --keep 1 --dry-run
audit_end prune-preview
audit_begin /tmp
roam prune --logs --keep 1 --yes
audit_end prune ".local/state/nix-roam/$old"
test ! -e "$state/$old"
test -f "$state/mnt.log"
roam backup --verify
id="$(roam restore --list | awk '$2=="snapshot" {print $1}')"
# Age one unreferenced test snapshot. Keep the real restore source intact.
old="$(roam backup)"
old="${old##*/}"
dir="$state/snapshots/$old"
sed -i 's/"created": "[0-9]*-[0-9]*"/"created": "20010101-000000"/' "$dir/manifest.json"
sha256sum <"$dir/manifest.json" | cut -d' ' -f1 > "$dir/manifest.sha256"
audit_begin /tmp
roam prune --snapshots --list --keep 1 >/tmp/snapshot-plan
roam prune --snapshots --dry-run --keep 1
audit_end snapshot-preview
assert_clean /tmp/snapshot-plan
grep -q "清理  $old  manual" /tmp/snapshot-plan
audit_begin /tmp
roam prune --snapshots --yes --keep 1
audit_end snapshot-prune .local/state/nix-roam/snapshots \
  ".local/state/nix-roam/snapshots/$old" ".local/state/nix-roam/snapshots/$old/*"
test ! -e "$dir"
roam backup --verify
rm "$HOME/.bash_login"
echo '{"modules":["rust"]}' > "$file"
roam restore "$id" --dry-run
test ! -e "$HOME/.bash_login"
mkdir -m 700 "$state/transactions/restore-complete.00000001"
roam restore "$id" --replace "$file" --yes
test -f "$state/transactions/restore-complete.00000001/record/plan.json"
roam prune --snapshots --list >/tmp/restore-refs
grep -q "引用 source  $id" /tmp/restore-refs
grep -q "引用 pre-restore .* pre-restore " /tmp/restore-refs
grep -qx '#recover' "$HOME/.bash_login"
jq -e '.modules==[] and .layout=="scenarios-v1"' "$file" >/dev/null
test "$(readlink "$HOME/.profile")" = "$before"
test "$(roam restore --list | wc -l)" = 3
roam restore "$id" --yes
# Seed an expired duplicate history in the isolated HOME. The retained
# original must still pin both snapshots after the journal cleanup.
tx="$state/transactions"
expired=restore-complete.00000000
cp -a "$tx"/restore-complete.*/ "$tx/$expired"
mkdir -p "$state/backups"
copy=local.x86_64-linux.json
for n in 00000000 11111111; do
  printf '{"host":"x86_64-linux","modules":["rust"]}\n' > "$state/backups/$copy.$n"
  chmod 600 "$state/backups/$copy.$n"
done
touch -d '365 days ago' "$tx/$expired" "$state/backups/$copy.00000000"
audit_begin /tmp
roam prune --transactions --list --keep 1
roam prune --migrations --dry-run --keep 1
roam doctor --safety > /tmp/history-report
audit_end history-preview
assert_clean /tmp/history-report
audit_begin /tmp
roam prune --transactions --yes --keep 1
audit_end prune-restore .local/state/nix-roam/transactions \
  ".local/state/nix-roam/transactions/$expired" ".local/state/nix-roam/transactions/$expired/*"
test ! -e "$tx/$expired"
audit_begin /tmp
roam prune --migrations --yes --keep 1
audit_end prune-migrations ".local/state/nix-roam/backups/$copy.00000000"
test ! -e "$state/backups/$copy.00000000"
test -f "$state/backups/$copy.11111111"
roam prune --snapshots --list >/tmp/kept-refs
cmp /tmp/restore-refs /tmp/kept-refs
roam backup --verify
test "$(roam restore --list | wc -l)" = 3
audit_begin /tmp
roam switch
audit_end switch "${managed[@]}" "${nix_paths[@]}" '.local/state/nix-roam/switch-*.log'
roam backup --adopt
cd "$HOME"
roam backup --list
roam backup --verify
if grep -rFq '#private-test' "$state"; then exit 1; fi
cd "$HOME/nix-roam"
g="$(readlink -f "$HOME/.local/state/home-manager/gcroots/current-home")"
tools="$(readlink -f "$g/home-path")/bin"
profile="$HOME/.nix-profile/manifest.json"
jq -Sc '.elements|del(."home-manager-path")' "$profile" > "$HOME/others"
echo '#later' >> "$HOME/.zshrc"
cp "$file" "$HOME/selection"
audit_begin /tmp
roam uninstall --dry-run
roam uninstall </dev/null
test -L "$HOME/.profile"
test -L "$HOME/.config/nix-roam/bashrc"
test ! -e "$state/transactions/uninstall.pending"
audit_end preview-and-decline
audit_begin /tmp
roam uninstall --yes
hash -r
audit_end uninstall "${managed[@]}" "${nix_paths[@]}" .bashrc .config/fish/config.fish .zshrc \
  .gitconfig .local/state/nix-roam/snapshots '.local/state/nix-roam/snapshots/*' \
  .local/state/nix-roam/transactions '.local/state/nix-roam/transactions/uninstalled*'
test ! -e "$HOME/.nix-profile/bin/roam"
test -x "$HOME/.nix-profile/bin/nix"
grep -qx keep "$HOME/.nix-profile/share/unrelated"
test -x "$HOME/.nix-profile/bin/home-manager"
test ! -L "$HOME/.local/state/home-manager/gcroots/current-home"
test ! -L "$HOME/.local/state/nix/profiles/home-manager"
nix --version
native_files >/tmp/native.after
cmp /tmp/native.before /tmp/native.after
login_snapshot >/tmp/login.after
diff -u /tmp/login.before /tmp/login.after
bash packages/roam.sh uninstall --yes
export PATH="$tools:$PATH"
bash packages/roam.sh doctor --safety > /tmp/removed.log
grep -q "已有完整卸载回执" /tmp/removed.log
bash packages/roam.sh prune --snapshots --list >/tmp/uninstall-refs
grep -q "引用 pre-uninstall .* pre-uninstall " /tmp/uninstall-refs
jq -Sc '.elements' "$profile" | cmp - "$HOME/others"
printf 'export FIXTURE_RC=zsh\n#later\n' | cmp - "$HOME/.zshrc"
printf 'set -gx FIXTURE_RC fish\n' | cmp - "$HOME/.config/fish/config.fish"
grep -qx '#old-nix' "$HOME/.config/nix/nix.conf"
grep -qx '#orig' "$HOME/.bashrc"
test ! -e "$HOME/.config/nix-roam/bashrc" && test ! -L "$HOME/.config/nix-roam/bashrc"
test "$(grep -c '# >>> nix-roam session >>>' "$HOME/.bashrc")" = 0
grep -qx '#private-test' "$HOME/.ssh/id_ed25519"
cmp "$file" "$HOME/selection"
roam backup --verify
mkdir -m 700 "$state/transactions/uninstall-complete.00000001"
echo '#second' > "$HOME/.bashrc"
export PATH="$HOME/.nix-profile/bin:/usr/bin:/bin"
bash bootstrap/bootstrap.sh </dev/null
roam backup --verify
test -f "$HOME/.config/nix/nix.conf.backup"
cmp "$HOME/first" "$state/transactions/uninstall-complete.00000001/record/baseline/manifest.json"
roam prune --snapshots --list >/tmp/archived-refs
grep -q "引用 pre-uninstall " /tmp/archived-refs
# Three deliberate edits after installation: reclaim a managed file, replace
# another with a native link, and customize the inside of a loader.
test -L "$HOME/.profile"
test -L "$HOME/.ssh/config"
unlink "$HOME/.profile"
echo '#personal' > "$HOME/.profile"
chmod 600 "$HOME/.profile"
unlink "$HOME/.ssh/config"
echo '#personal-hosts' > "$HOME/.ssh/local"
ln -s local "$HOME/.ssh/config"
sed -i '/^# >>> nix-roam session >>>/a # personal change' "$HOME/.zshrc"
grep -qx '# personal change' "$HOME/.zshrc"
cp "$HOME/.zshrc" /tmp/edited
roam uninstall --yes
hash -r
grep -qx '#second' "$HOME/.bashrc"
grep -qx '#personal' "$HOME/.profile"
test "$(stat -c %a "$HOME/.profile")" = 600
test "$(readlink "$HOME/.ssh/config")" = local
grep -qx '#personal-hosts' "$HOME/.ssh/local"
cmp /tmp/edited "$HOME/.zshrc"
assert_clean "$state" "$HOME/nix-roam" /tmp/doctor.log
grep -Fqx "access-tokens = github.com=$canary" "$token"
SANDBOX
  echo "lifecycle $scenario: PASS"
}
for scenario in storage foreign legacy empty regular; do sandbox "$scenario"; done
echo 'lifecycle: PASS'
