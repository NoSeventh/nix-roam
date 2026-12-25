#!/usr/bin/env bash
# Run both entry points with only fixture commands, paths and dotfiles.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" XDG_STATE_HOME="$work/state" TRACE="$work/trace"
export CLONE_DIR="$work/repo" FIXTURE="$work"
bin="$work/bin"
entry="$CLONE_DIR/bootstrap/bootstrap.sh"
umask 022
mkdir -p "$CLONE_DIR/bootstrap" "$bin" "$work/nix" "$HOME/.ssh"
mkdir -p "$CLONE_DIR/packages/roam"
cp "$repo"/packages/roam/{backup,lifecycle}.sh "$CLONE_DIR/packages/roam/"
touch "$CLONE_DIR/flake.nix" "$CLONE_DIR/flake.lock"
for name in bootstrap linux user nix; do
  sed -e "s|/usr/sbin:/usr/bin:/sbin:/bin|$bin|g" -e "s|/etc/wsl.conf|$work/etc/wsl.conf|g" \
    -e "s|/etc/NIXOS|$work/NIXOS|g" -e "s| /nix| $work/nix|g" \
    -e "s|\[ -S $work/nix/|[ -f $work/nix/|g" \
    -e "s|/run/systemd/system|$work/systemd|g" -e "s|/etc/nix|$work/etc/nix|g" \
    "$repo/bootstrap/$name.sh" > "$CLONE_DIR/bootstrap/$name.sh"
done
# The host has no jq. Only the built Home Manager profile provides it.
jq --arg dir "$HOME" '.homeDirectory=$dir' "$repo/tests/fixtures/meta-good/meta.json" > "$CLONE_DIR/meta.json"
for cmd in cat cp df dirname grep head ln mkdir mv sed tee stat readlink sha256sum rmdir mktemp find; do
  ln -s "$(command -v "$cmd")" "$bin/$cmd"
done
ln -s "$BASH" "$bin/bash"
ln -s "$BASH" "$bin/sh"
ln -s "$BASH" "$bin/tar"
profile="$work/generation/home-path/bin"
mkdir -p "$profile"
for cmd in jq mktemp rm find; do ln -s "$(command -v "$cmd")" "$profile/$cmd"; done
ln -s "$(command -v mv)" "$profile/mv"
ln -s "$BASH" "$profile/bash"
stub() {
  { printf '#!%s\nset -eu\n' "$BASH"; cat; } > "$1"
  chmod +x "$1"
}
# The private /etc fixture stands in for root-owned files, including in
# unprivileged Nix builders. Keep all remaining stat fields real.
mv "$bin/stat" "$work/stat"
stub "$bin/stat" <<'EOF'
if [ "$2" = %u ] && [[ "$3" = "$FIXTURE/etc"* ]]; then
  echo "${ADMIN_UID:-0}"
else
  exec "$FIXTURE/stat" "$@"
fi
EOF
stub "$bin/uname" <<'EOF'
case "$1" in
  -s) echo Linux ;;
  -r) echo 6.18-microsoft-standard-WSL2 ;;
  -m) echo "${ARCH:-x86_64}" ;;
esac
EOF
stub "$bin/id" <<'EOF'
if [ "${1:-}" = tester ] && [ "${MISSING_USER:-}" = yes ]; then exit 1; fi
echo "${LOGIN:-tester}"
EOF
stub "$bin/date" <<'EOF'
echo stamp
EOF
stub "$bin/sudo" <<'EOF'
echo "sudo $*" >> "$TRACE"
if [ "$1" = -- ]; then
  shift
  [[ "$1" == "$FIXTURE/bin/"* ]] || exit 89
fi
case "${1##*/}" in
  -v) exit "${SUDO_RC:-0}" ;;
  -u|--login) exit 0 ;;
  useradd|usermod|passwd) exec "$@" ;;
  grep|mkdir|tee|sed|cp)
    [[ "${!#}" == "$FIXTURE/etc/"* ]] || exit 90
    exec "$@" ;;
  *) exit 90 ;;
esac
EOF
stub "$bin/curl" <<'EOF'
echo "curl $*" >> "$TRACE"
case "$2" in
  */bootstrap/bootstrap.sh) cat "$CLONE_DIR/bootstrap/bootstrap.sh" ;;
  */archive/master.tar.gz) echo fixture ;;
  https://install.determinate.systems/nix)
    echo 'test "$1" = install && cp "$FIXTURE/nix-stub" "$FIXTURE/bin/nix"' ;;
  https://nixos.org/nix/install)
    echo 'test "$1" = --no-daemon && cp "$FIXTURE/nix-stub" "$FIXTURE/bin/nix"' ;;
  *) exit 91 ;;
esac
EOF
stub "$work/nix-stub" <<'EOF'
echo "nix $*" >> "$TRACE"
if [ "${ORIGINAL:-}" = yes ]; then grep -qx original "$HOME/.bashrc"; fi
case "$1" in
  --extra-experimental-features)
    [[ "$*" == *"store info" || "$*" == *"store ping" ]] || exit 93
    [ "${FAIL_AT:-}" != store ] || exit 44 ;;
  profile)
    [ "${FAIL_AT:-}" != profile ] || exit 41
    mkdir -p "$HOME/.nix-profile/bin"
    cp "$FIXTURE/hm" "$HOME/.nix-profile/bin/home-manager" ;;
  build)
    [ "${FAIL_AT:-}" != build ] || exit 42
    echo "$FIXTURE/generation" ;;
  *) exit 92 ;;
esac
EOF
stub "$work/hm" <<'EOF'
echo "hm $*" >> "$TRACE"
[ ! -f "$HOME/.profile" ]
case "${FAIL_AT:-}" in
  switch) exit 43 ;;
  HUP|INT|TERM) kill -s "$FAIL_AT" "$PPID"; exit 1 ;;
  occupied)
    echo new > "$HOME/.ssh/config"
    ln -s missing "$HOME/.profile"
    exit 44 ;;
esac
EOF
stub "$profile/env" <<'EOF'
[ "$1" = -i ]
[[ "$*" == *"$FIXTURE/generation/home-path/bin/bash -lc "* ]]
echo login >> "$TRACE"
[ "${FAIL_AT:-}" != login ]
EOF

count=0
run_case() {
  local expected="$1" rc=0
  shift
  : > "$TRACE"
  output="$(PATH="$bin" NIX_INSTALL_MODE="${MODE:-auto}" bash "$@" </dev/null 2>&1)" || rc=$?
  if [ "$rc" != "$expected" ]; then
    printf 'bootstrap-flow: expected %s, got %s\n%s\n' "$expected" "$rc" "$output" >&2
    exit 1
  fi
  count=$((count + 1))
}
trap 'echo "bootstrap-flow: failed at line $LINENO" >&2' ERR
echo original > "$HOME/.bashrc"
echo original > "$HOME/.ssh/config"
echo original > "$HOME/.profile"
ln -s missing "$HOME/.gitconfig"
echo '{"modules":[]}' > "$CLONE_DIR/local.x86_64-linux.json"
# shellcheck source=/dev/null
source "$repo/tests/file-audit.sh"
audit_begin "$work"
run_case 0 "$entry" --check
audit_end preflight
[[ "$output" == *WSL2*local.x86_64-linux.json*".profile"* ]]
[[ "$output" != *"待备份      $HOME/.bashrc"* ]]
[ ! -s "$TRACE" ]
ARCH=aarch64 run_case 0 "$entry" --check aarch64-linux
[[ "$output" == *aarch64-linux*默认* ]]
HOME="$work/unexpected" run_case 1 "$entry"
[[ "$output" == *目标家目录* ]]
LOGIN=other run_case 1 "$entry" --check
MODE=multi run_case 1 "$entry" --check
MODE=bad run_case 1 "$entry"
run_case 2 "$entry" --check x86_64-linux extra
mv "$CLONE_DIR/meta.json" "$work/meta"
echo '{"username":"tester"}' > "$CLONE_DIR/meta.json"
run_case 1 "$entry"
mv "$work/meta" "$CLONE_DIR/meta.json"
[ ! -d "$XDG_STATE_HOME" ] && [ ! -d "$HOME/.config" ] || exit 1
mv "$bin/tar" "$work/tar"
run_case 1 "$entry" --check
[[ "$output" == *tar* ]]
mv "$work/tar" "$bin/tar"
cp "$CLONE_DIR/meta.json" "$work/good"
jq '.homeDirectory="/srv/../other"' "$work/good" > "$CLONE_DIR/meta.json"
run_case 1 "$entry" --check
jq 'del(.homeDirectory)' "$work/good" > "$CLONE_DIR/meta.json"
run_case 1 "$entry" --check
[[ "$output" == *"/home/tester"* ]]
mv "$work/good" "$CLONE_DIR/meta.json"

LOGIN=other run_case 1 "$entry"
[[ "$output" == *--create-user* ]]
LOGIN=other run_case 1 "$entry" --create-user
[[ "$output" == *系统已存在用户* ]]
[ ! -s "$TRACE" ]
[ ! -d "$HOME/.config" ]

# Even with an existing Nix, validate before it can open a special file.
mkdir -p "$HOME/.config/nix"
ln "$HOME/.bashrc" "$HOME/.config/nix/nix.conf"
cp "$work/nix-stub" "$bin/nix"
run_case 1 "$entry" --check
test ! -s "$TRACE"
run_case 1 "$entry"
test ! -s "$TRACE"
grep -qx original "$HOME/.bashrc"
unlink "$bin/nix"
unlink "$HOME/.config/nix/nix.conf"
rmdir "$HOME/.config/nix" "$HOME/.config"
# A pre-existing /nix must be a real empty directory owned by the user.
touch "$work/nix/.hidden"
run_case 1 "$entry" --check
[[ "$output" == *非空* ]]
run_case 1 "$entry"
[ ! -s "$TRACE" ] && [ -f "$work/nix/.hidden" ] || exit 1
rm "$work/nix/.hidden"
mv "$work/nix" "$work/empty"
ln -s "$work/empty" "$work/nix"
run_case 1 "$entry" --check
[[ "$output" == *不会接管* ]] || { printf "%s\n" "$output" >&2; exit 1; }
rm "$work/nix"
mv "$work/empty" "$work/nix"

run_case 2 "$entry" --grant-admin
run_case 2 "$entry" --wsl-default
LOGIN=other MISSING_USER=yes run_case 1 "$entry" --create-user --check
[[ "$output" == *已有路径* ]]
cp "$CLONE_DIR/meta.json" "$work/orig-meta"
jq --arg home "$work/newhome" '.homeDirectory=$home' "$work/orig-meta" > "$CLONE_DIR/meta.json"
ln -s missing "$work/newhome"
LOGIN=other MISSING_USER=yes run_case 1 "$entry" --create-user --check
rm "$work/newhome"
LOGIN=other MISSING_USER=yes run_case 0 "$entry" --check --create-user --grant-admin --wsl-default
[[ "$output" == *管理组=true*WSL*true* ]]
[ ! -s "$TRACE" ]
LOGIN=other MISSING_USER=yes run_case 1 "$entry" --create-user
[[ "$output" == *交互终端* ]]
[ ! -s "$TRACE" ]

# Only the copied user.sh simulates a tty and an unprivileged caller.
cp "$CLONE_DIR/bootstrap/user.sh" "$work/orig-user"
# shellcheck disable=SC2016  # 匹配副本中的字面量 $EUID。
sed -e 's/\[ ! -t 0 \]/false/' \
  -e 's/"$EUID"/1001/g' "$work/orig-user" > "$CLONE_DIR/bootstrap/user.sh"
mkdir -p "$work/etc"
chmod 755 "$work/etc"
printf '[boot]\nsystemd=true\n' > "$work/etc/wsl.conf"
for cmd in useradd usermod passwd; do
  stub "$bin/$cmd" <<'STUB'
echo "${0##*/} $*" >> "$TRACE"
STUB
done
ln -s "$(command -v tr)" "$bin/tr"
create_case() {
  local rc=0
  : > "$TRACE"
  output="$(PATH="$bin" LOGIN=other MISSING_USER=yes bash "$entry" --create-user "$@" <<<y 2>&1)" || rc=$?
  if [ "$rc" != 0 ]; then echo "$output" >&2; exit 1; fi
  grep -Fq "useradd -m -d $work/newhome" "$TRACE"
  grep -Fq 'passwd tester' "$TRACE"
  grep -Fq 'sudo --login --user tester' "$TRACE"
  count=$((count + 1))
}
create_case
if grep -Eq 'usermod|wsl.conf' "$TRACE"; then exit 1; fi
[ ! -e "$work/etc/wsl.conf.bak-stamp" ]
create_case --grant-admin --wsl-default
grep -Fxq 'usermod -aG sudo tester' "$TRACE"
grep -Fxq 'usermod -aG wheel tester' "$TRACE"
grep -Fxq 'default=tester' "$work/etc/wsl.conf"
grep -Fxq 'systemd=true' "$work/etc/wsl.conf.bak-stamp"
mv "$work/orig-user" "$CLONE_DIR/bootstrap/user.sh"
mv "$work/orig-meta" "$CLONE_DIR/meta.json"

# Installer, CLI and pre-build must all precede moving any files.
export ORIGINAL=yes
state="$XDG_STATE_HOME/nix-roam"
FAIL_AT=profile run_case 41 "$entry"
test -f "$state/transactions/initial/complete"
test ! -e "$state/installation.json"
test ! -e "$state/transactions/writer.lock"
grep -qx original "$state/transactions/initial/files/0"
grep -qx 'curl -fsSL https://nixos.org/nix/install' "$TRACE"
grep -Fxq 'nix profile add --no-update-lock-file path:./.#homeConfigurations.x86_64-linux.config.programs.home-manager.package' "$TRACE"
FAIL_AT=build run_case 42 "$entry"
grep -Fxq "!include $HOME/.config/nix/github-access-tokens.conf" "$HOME/.config/nix/nix.conf"
[ "$(grep -c '^!include ' "$HOME/.config/nix/nix.conf")" = 1 ]
[ ! -e "$HOME/.config/nix/github-access-tokens.conf" ]
grep -qx original "$HOME/.bashrc"
[ ! -e "$HOME/.bashrc.bak-stamp" ]
# Interrupt each step of releasing the raw capture after baseline publication.
# A retry must use the original manifest even if a native file has changed.
raw="$state/transactions/initial"
# A multi-call coreutils binary dispatches by basename, including in Nix.
mkdir "$work/real"
mv "$profile/rm" "$work/real/rm"
stub "$profile/rm" <<'EOF_RM'
if [[ "${!#}" = */transactions/initial/"${FAIL_AT:-none}" ]]; then
  echo "interrupted $FAIL_AT" >> "$TRACE"
  exit 89
fi
exec "$FIXTURE/real/rm" "$@"
EOF_RM
FAIL_AT=files/0 run_case 1 "$entry"
grep -Fxq "interrupted files/0" "$TRACE"
test -f "$raw/files/0"
test ! -e "$state/transactions/writer.lock"
cp "$state/baseline/manifest.json" "$work/original-manifest"
echo edited > "$HOME/.profile"
FAIL_AT=files/3 run_case 1 "$entry"
grep -Fxq "interrupted files/3" "$TRACE"
test ! -e "$raw/files/0"
test -f "$raw/files/3"
grep -qx edited "$HOME/.profile"
grep -qx original "$state/baseline/files/3"
# An unexpected hidden entry or a changed remaining blob blocks all removal.
echo extra > "$raw/files/.unknown"
run_case 1 "$entry"
test -f "$raw/files/3"
mv "$raw/files/.unknown" "$work/extra"
mv "$raw/files/3" "$work/three"
echo changed > "$raw/files/3"
run_case 1 "$entry"
grep -qx changed "$raw/files/3"
mv "$work/three" "$raw/files/3"
FAIL_AT=index run_case 1 "$entry"
grep -Fxq "interrupted index" "$TRACE"
test -f "$raw/index"
test ! -e "$raw/files/3"
FAIL_AT=complete run_case 1 "$entry"
grep -Fxq "interrupted complete" "$TRACE"
test ! -e "$raw/index"
test -f "$raw/complete"
grep -qx edited "$HOME/.profile"
cmp "$state/baseline/manifest.json" "$work/original-manifest"
echo original > "$HOME/.profile"
echo prior > "$HOME/.ssh/config.bak-stamp"
run_case 1 "$entry"
grep -qx original "$HOME/.bashrc"
grep -qx prior "$HOME/.ssh/config.bak-stamp"
test ! -e "$raw"
rm "$HOME/.ssh/config.bak-stamp"
manifest="$state/baseline/manifest.json"
jq -e '.kind=="baseline" and .hadNix==false and .hadHomeManager==false and
  any(.files[]; .path==".config/nix/nix.conf" and .type=="absent") and
  any(.files[]; .path==".gitconfig" and .type=="link")' "$manifest" >/dev/null
cmp "$HOME/.bashrc" "$state/baseline/files/0"
cp "$manifest" "$work/baseline-copy"
# Deliver a real signal after bootstrap has moved this run's dotfiles.
for pair in HUP:129 INT:130 TERM:143; do
  FAIL_AT="${pair%:*}" run_case "${pair#*:}" "$entry"
  test ! -e "$state/installation.json"
  test ! -e "$state/transactions/writer.lock"
  grep -qx original "$HOME/.bashrc"
  test ! -e "$HOME/.bashrc.bak-stamp"
  for f in .profile .ssh/config; do
    grep -qx original "$HOME/$f"
    test ! -e "$HOME/$f.bak-stamp"
  done
  cmp "$manifest" "$work/baseline-copy"
done
FAIL_AT=switch run_case 43 "$entry"
test ! -e "$state/installation.json"
test ! -e "$state/transactions/writer.lock"
for f in .bashrc .profile .ssh/config; do
  grep -qx original "$HOME/$f"
  [ ! -e "$HOME/$f.bak-stamp" ]
done
FAIL_AT=occupied run_case 44 "$entry"
grep -qx original "$HOME/.bashrc"
[ ! -e "$HOME/.bashrc.bak-stamp" ]
[ -L "$HOME/.profile" ]
grep -qx original "$HOME/.profile.bak-stamp"
grep -qx new "$HOME/.ssh/config"
grep -qx original "$HOME/.ssh/config.bak-stamp"
unset ORIGINAL
rm "$HOME/.ssh/config"
FAIL_AT=login run_case 1 "$entry"
jq -e '.origin=="baseline" and .reference=="baseline"' "$state/installation.json" >/dev/null
cp "$state/installation.json" "$work/installation-copy"
[ ! -e "$HOME/.ssh/config" ]
grep -qx original "$HOME/.ssh/config.bak-stamp"
[ -L "$HOME/.gitconfig" ]

# Repeat from the compatibility entry with managed files and an existing CLI.
mv "$HOME/.config/nix/nix.conf" "$work/managed"
ln -s "$work/managed" "$HOME/.config/nix/nix.conf"
cp "$work/managed" "$work/before"
run_case 0 "$CLONE_DIR/bootstrap/linux.sh"
[ "$(cat "$TRACE")" = 'nix --extra-experimental-features nix-command store info
nix build --no-link --no-update-lock-file --print-out-paths path:./.#homeConfigurations.x86_64-linux.activationPackage
hm switch -b backup --flake path:./.#x86_64-linux
login' ]
cmp "$work/before" "$work/managed"
grep -q '首次激活已完成' "$XDG_STATE_HOME/nix-roam/"linux-stamp.*.log

# Simulate a daemon socket in the copied scripts. No systemd, sudo, Git, curl,
# host jq or host mv. An inaccessible store must not cause a reinstall.
socket="$work/nix/var/nix/daemon-socket/socket"
mkdir -p "$(dirname "$socket")"
touch "$socket"
for cmd in curl sudo mv; do mv "$bin/$cmd" "$work/$cmd"; done
run_case 0 "$entry" --check
[[ "$output" == *multi* ]]
[ ! -s "$TRACE" ]
FAIL_AT=store run_case 1 "$entry"
[[ "$output" == *无法连接* ]]
if grep -Eq 'build|profile|curl|sudo|hm switch' "$TRACE"; then exit 1; fi
run_case 0 "$entry"
[[ "$output" == *复用已有* ]]
[ ! -d "$work/etc/nix" ]
for cmd in curl sudo mv; do mv "$work/$cmd" "$bin/$cmd"; done
run_case 0 "$entry"
if grep -q '^sudo ' "$TRACE"; then exit 1; fi
SUDO_RC=1 run_case 0 "$entry" --configure-daemon
grep -Fxq 'sudo -v' "$TRACE"
[ ! -d "$work/etc/nix" ]
rm "$socket"

# Existing user Nix wins even on a systemd host. No privilege checks in --check.
mkdir -p "$work/systemd" "$work/nix/store"
mv "$bin/nix" "$HOME/.nix-profile/bin/nix"
run_case 0 "$entry" --check
[[ "$output" == *single*".nix-profile/bin/nix"* ]]
[ ! -s "$TRACE" ]
MODE=multi run_case 0 "$entry" --check
[ ! -s "$TRACE" ]
MODE=multi run_case 0 "$entry" --configure-daemon
grep -Fxq '!include nix.custom.conf' "$work/etc/nix/nix.conf"
grep -Fxq 'trusted-substituters = https://cache.example.org/store' "$work/etc/nix/nix.custom.conf"
grep -q '^extra-trusted-public-keys = cache.example.org-1:' "$work/etc/nix/nix.custom.conf"
if grep -q 'trusted-users' "$work/etc/nix/nix.custom.conf"; then exit 1; fi
cmp "$work/before" "$work/managed"
MODE=multi run_case 0 "$entry" --configure-daemon
if grep -q '^sudo ' "$TRACE"; then exit 1; fi

# Unsafe administrative destinations fail before any privilege request.
custom="$work/etc/nix/nix.custom.conf"
ADMIN_UID=1234 MODE=multi run_case 1 "$entry" --configure-daemon
if grep -q '^sudo ' "$TRACE"; then exit 1; fi
ln "$custom" "$work/alias"
MODE=multi run_case 1 "$entry" --configure-daemon
if grep -q '^sudo ' "$TRACE"; then exit 1; fi
unlink "$work/alias"
chmod 777 "$work/etc/nix"
MODE=multi run_case 1 "$entry" --configure-daemon
if grep -q '^sudo ' "$TRACE"; then exit 1; fi
chmod 755 "$work/etc/nix"
# Preserve an existing administrator list. A repeat needs no privilege.
custom="$work/etc/nix/nix.custom.conf"
echo 'trusted-substituters = https://admin.example.org' > "$custom"
MODE=multi run_case 0 "$entry" --configure-daemon
grep -Fxq 'trusted-substituters = https://admin.example.org' "$custom"
grep -Fxq 'extra-trusted-substituters = https://cache.example.org/store' "$custom"
cp "$custom" "$work/expected"
MODE=multi run_case 0 "$entry" --configure-daemon
cmp "$custom" "$work/expected"
if grep -q '^sudo ' "$TRACE"; then exit 1; fi

# Existing store without a visible Nix must never be reinstalled or chowned.
mv "$HOME/.nix-profile/bin/nix" "$work/existing-nix"
run_case 1 "$entry" --check
[[ "$output" == *恢复*Nix*PATH* ]]
run_case 1 "$entry"
[ ! -s "$TRACE" ]
daemon_bin="$work/nix/var/nix/profiles/default/bin"
mkdir -p "$daemon_bin"
mv "$work/existing-nix" "$daemon_bin/nix"
run_case 0 "$entry" --check
[[ "$output" == *profiles/default/bin/nix* ]]
[ ! -s "$TRACE" ]
mv "$daemon_bin/nix" "$HOME/.nix-profile/bin/nix"

# Downloaded legacy script delegates checkout detection to the new entry.
mkdir -p "$CLONE_DIR/.git" "$work/raw"
cp "$CLONE_DIR/bootstrap/"{bootstrap,linux}.sh "$work/raw/"
# No Git in PATH. Simulate fetching an archive into a fresh directory.
rm "$bin/tar"
stub "$bin/tar" <<'EOF'
[ "$*" = "-xz -C $CLONE_DIR --strip-components=1" ]
read -r data
[ "$data" = fixture ]
cp -R "$FIXTURE/repo/bootstrap" "$FIXTURE/repo/packages" "$FIXTURE/repo/"{meta.json,flake.nix,flake.lock} "$CLONE_DIR/"
EOF
CLONE_DIR="$work/archive" run_case 0 "$work/raw/bootstrap.sh"
grep -Fq '/archive/master.tar.gz' "$TRACE"
grep -Fxq 'hm switch -b backup --flake path:./.#x86_64-linux' "$TRACE"
stub "$bin/git" <<'EOF'
[ "$*" = "-C $CLONE_DIR config --get remote.origin.url" ]
echo nixos-niri-noctalia
EOF
run_case 1 "$work/raw/bootstrap.sh" --check
[ ! -s "$TRACE" ]
run_case 0 "$work/raw/bootstrap.sh"
grep -Fxq 'hm switch -b backup --flake path:./.#x86_64-linux' "$TRACE"
XDG_STATE_HOME="$work/arm-state" ARCH=aarch64 run_case 0 "$work/raw/linux.sh" aarch64-linux
grep -Fxq 'hm switch -b backup --flake path:./.#aarch64-linux' "$TRACE"
# Remote compatibility entry forwards the explicit daemon option.
MODE=multi run_case 0 "$work/raw/linux.sh" --configure-daemon
if grep -q '^sudo ' "$TRACE"; then exit 1; fi
run_case 1 "$work/raw/bootstrap.sh" --configure-daemon --check
[ ! -s "$TRACE" ]

# Fresh multi-user installation retains cache setup. Even with a shadow
# sudo in the caller PATH, admin commands only use the host fixture.
mv "$HOME/.nix-profile/bin/nix" "$work/previous-nix"
mv "$work/nix" "$work/previous-store"
mv "$work/etc/nix" "$work/previous-cache"
mkdir "$work/shadow"
stub "$work/shadow/sudo" <<'STUB'
echo wrong-sudo >> "$TRACE"
exit 99
STUB
bin="$work/shadow:$bin"
run_case 0 "$entry" --check
[ ! -s "$TRACE" ]
run_case 0 "$entry"
grep -Fxq 'sudo -v' "$TRACE"
grep -Fxq 'curl -fsSL https://install.determinate.systems/nix' "$TRACE"
grep -Fxq '!include nix.custom.conf' "$work/etc/nix/nix.conf"
if grep -q wrong-sudo "$TRACE"; then exit 1; fi
cmp "$work/baseline-copy" "$manifest"
cmp "$work/installation-copy" "$state/installation.json"
echo "bootstrap-flow: $count passed, 0 failed"
