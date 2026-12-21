#!/usr/bin/env bash
# Synchronize real CLI processes on pipes, not timing assumptions. Only
# disposable data and stubs may reach Nix, activation, SSHFS or GC.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "host-concurrency: failed at line $LINENO" >&2' ERR
export HOME="$work/home" XDG_STATE_HOME="$work/state"
mkdir -p "$work/bin" "$HOME" "$work/repo/modules"
cd "$work/repo"
touch flake.nix
echo original > flake.lock
jq --arg user "$(id -un)" --arg home "$HOME" '.username=$user | .homeDirectory=$home' "$repo/meta.json" > meta.json
cp "$repo/modules/registry.json" modules/
cp -R "$repo/bootstrap" "$repo/packages" .
chmod -R u+w bootstrap packages
# Nix builders lack /usr/bin/id. Use the same fixture for host lookups,
# and allow no fallback to a real installer, GC, mount or privileged tool.
ln -s "$(command -v id)" "$work/bin/id"
sed -i "s|/usr/sbin:/usr/bin:/sbin:/bin|$work/bin|g" bootstrap/user.sh
cli="$PWD/packages/roam.sh"
host="$(uname -m)-linux"
if [ "$host" = arm64-linux ]; then host=aarch64-linux; fi
file="local.$host.json"
printf '{"host":"%s","modules":["rust"]}\n' "$host" > "$file"
echo before > "$HOME/.bashrc"
tx="$XDG_STATE_HOME/nix-roam/transactions"
lock="$tx/writer.lock"
export REAL_MV REAL_CAT
REAL_MV="$(command -v mv)"
REAL_CAT="$(command -v cat)"
mkfifo "$work/ready" "$work/release"
exec 7<>"$work/ready" 8<>"$work/release"
# Both directions have a timeout, including when a test assertion aborts.
for name in nh nix nix-collect-garbage mv cat tee findmnt sshfs sudo curl; do
  printf '#!%s\n' "$BASH" > "$work/bin/$name"
  cat >> "$work/bin/$name" <<'STUB'
set -eu
barrier() {
  echo ready >&7
  read -r -t 20 _ <&8 || exit 90
}
case "${0##*/}" in
  nh|nix-collect-garbage)
    if [ "${HOLD:-}" = "${0##*/}" ]; then barrier; fi
    echo diagnostic
    exit "${RESULT:-0}" ;;
  nix)
    if [[ "$*" = *"store info" ]]; then exit 0; fi
    if [ "$*" = 'flake update' ]; then
      echo partial > flake.lock
      barrier
      echo complete > flake.lock
      exit 0
    fi
    exit 95 ;;
  cat)
    if [ "${HOLD:-}" = backup ] && [ "${1:-}" = "$HOME/.bashrc" ]; then barrier; fi
    exec "$REAL_CAT" "$@" ;;
  mv)
    if [ "${HOLD:-}" = module ] && [[ "${!#}" = *local.*.json ]]; then barrier; fi
    if [ "${HOLD:-}" = restore ] && [ "${!#}" = ./.bashrc ]; then barrier; fi
    exec "$REAL_MV" "$@" ;;
  tee)
    "$REAL_CAT"
    if [ "${BROKEN_LOG:-}" = yes ]; then exit 1; fi ;;
  findmnt)
    if [ "${HOLD:-}" = mount ]; then barrier; exit 0; fi
    exit 1 ;;
  *) exit 97 ;;
esac
STUB
  chmod +x "$work/bin/$name"
done
export PATH="$work/bin:$PATH"
count=0
start() {
  local hold="$1" response
  shift
  HOLD="$hold" bash "$cli" "$@" >"$work/first" 2>&1 &
  writer=$!
  if ! read -r -t 15 response <&7; then cat "$work/first" >&2; exit 1; fi
  test "$response" = ready
  test -d "$lock"
}
finish() {
  echo resume >&8
  wait "$writer" || { cat "$work/first" >&2; exit 1; }
  test ! -e "$lock"
}
blocked() {
  local rc=0
  "$@" >"$work/second" 2>&1 || rc=$?
  if [ "$rc" != 1 ] || ! grep -q '写入锁已存在' "$work/second"; then
    cat "$work/second" >&2
    exit 1
  fi
  test -d "$lock"
  count=$((count+1))
}
start nh switch
blocked bash "$cli" switch
blocked env NIX_INSTALL_MODE=single bash bootstrap/bootstrap.sh
blocked bash "$cli" gc --all
blocked bash "$cli" mnt start
touch -d "120 days ago" "$XDG_STATE_HOME"/nix-roam/doctor-20250101-00000{1,2}.log
blocked bash "$cli" prune --logs --keep 1 --yes
bash "$cli" prune --dry-run --keep 1 >/dev/null
blocked bash "$cli" update --all
bash "$cli" gc --dry-run >/dev/null
bash "$cli" backup --dry-run >/dev/null
test -d "$lock"
finish
start nix-collect-garbage gc
blocked bash "$cli" switch
finish
start mount mnt start
blocked bash "$cli" backup
finish
start module module enable go
blocked bash "$cli" module disable rust
finish
jq -e '(.modules|sort)==["go","rust"]' "$file" >/dev/null
start nix update --all
grep -qx partial flake.lock
blocked bash "$cli" backup
finish
grep -qx complete flake.lock
start backup backup
blocked bash "$cli" update --all
finish
id="$(bash "$cli" backup --list | cut -f1)"
unlink "$HOME/.bashrc"
start restore restore "$id" --yes
blocked bash "$cli" backup
blocked bash "$cli" module disable rust
finish
grep -qx before "$HOME/.bashrc"
bash "$cli" backup --verify >/dev/null

# A recording failure must not hide either command success or failure.
for pair in 0:74 43:43; do
  rc=0
  BROKEN_LOG=yes RESULT="${pair%:*}" bash "$cli" switch >"$work/report" 2>&1 || rc=$?
  test "$rc" = "${pair#*:}"
  grep -q "日志写入不完整，命令退出码 ${pair%:*}" "$work/report"
  test ! -e "$lock"
  count=$((count+1))
done

# Kill only our own disposable lock holder. SIGKILL bypasses EXIT traps,
# so the stale lock must remain until an operator explicitly removes it.
for signal in TERM HUP KILL; do
  bash -c '
    source "$1"
    life_init "$2"
    life_lock
    echo ready >&7
    read -r -t 20 _ <&8
  ' holder "$cli" "$host" &
  writer=$!
  read -r -t 15 _ <&7
  test -d "$lock"
  kill -s "$signal" "$writer"
  rc=0
  wait "$writer" 2>/dev/null || rc=$?
  case "$signal:$rc" in
    HUP:129|TERM:143) test ! -e "$lock" ;;
    KILL:137)
      blocked bash "$cli" backup
      rmdir "$lock" ;;
    *) exit 1 ;;
  esac
  count=$((count+1))
done
bash "$cli" backup >/dev/null
bash "$cli" backup --verify >/dev/null
echo "host-concurrency: $count passed, 0 failed"
