#!/usr/bin/env bash
# Shell 函数替身通过被测命令间接调用，子 shell 中的环境修改仅在该用例内有效。
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1

STUBBIN="$(mktemp -d)" || exit 1
# --- mnt: direct SSHFS, without host-dependent probes ---
# shellcheck disable=SC2016
printf '#!%s\nprintf "findmnt:%%s\\n" "$*" >>"$MNT_LOG"\n[ "${MNT_MOUNTED:-1}" = 1 ] || [ -f "$MNT_READY" ]\n' "$BASH" >"$STUBBIN/findmnt"
# shellcheck disable=SC2016
printf '#!%s\nprintf "sshfs:%%s\\n" "$*" >>"$MNT_LOG"\n[ "${MNT_SSHFS_RC:-0}" = 0 ] || exit "$MNT_SSHFS_RC"\ntouch "$MNT_READY"\nsleep 2\n' "$BASH" >"$STUBBIN/sshfs"
printf '#!%s\nexit 0\n' "$BASH" >"$STUBBIN/flock"
# shellcheck disable=SC2016
printf '#!%s\nprintf "fusermount:%%s\\n" "$*" >>"$MNT_LOG"\nexit "${MNT_FUSERMOUNT_RC:-0}"\n' "$BASH" >"$STUBBIN/fusermount3"
chmod +x "$STUBBIN/findmnt" "$STUBBIN/sshfs" "$STUBBIN/flock" "$STUBBIN/fusermount3"
mntr() {
  (
    cd "$STUBBIN" || exit 9
    export PATH="$STUBBIN:$PATH"
    export XDG_STATE_HOME="$STUBBIN/state-root"
    export ROAM_MNT_MOUNT_POINT="$STUBBIN/mnt"
    export ROAM_MNT_STATE_DIR="$STUBBIN/state" MNT_LOG="$STUBBIN/mnt.log"
    export MNT_READY="$STUBBIN/mnt-ready"
    # shellcheck source=/dev/null
    . "$REPO/packages/roam.sh"
    kernel=Linux
    cmd_mnt "$@"
  )
}
out="$(mntr)"; rc=$?
expect_rc 'mnt: default status outside checkout' 0 "$rc"
expect_eq 'mnt: status output without log wrapper' "$out" "mounted: $STUBBIN/mnt"
out="$(export MNT_MOUNTED=1; mntr start)"; rc=$?
expect_rc 'mnt: start dispatch' 0 "$rc"
expect_eq "mnt: mounted start is silent" "$out" ""
if compgen -G "$STUBBIN/state-root/nix-roam/mnt-start-*.log" >/dev/null; then bad "mnt: redundant log"; else ok "mnt: no log for existing mount"; fi
if [[ "$(cat "$STUBBIN/mnt.log")" != *sshfs:* ]]; then ok 'mnt: start avoids duplicate mount'; else bad 'mnt: duplicate SSHFS'; fi
out="$(export MNT_MOUNTED=0; mntr start)"; rc=$?
expect_rc 'mnt: WSL direct start' 0 "$rc"
expect_sub "mnt: actual startup logs" "$out" "mnt-start-"
expect_sub 'mnt: direct sshfs invocation' "$(cat "$STUBBIN/mnt.log")" 'sshfs:'
expect_sub 'mnt: direct SSHFS never prompts for credentials' "$(cat "$STUBBIN/mnt.log")" 'BatchMode=yes,StrictHostKeyChecking=yes'
expect_sub 'mnt: mount check excludes autofs without resolving the path' "$(cat "$STUBBIN/mnt.log")" '--nocanonicalize --mountpoint'
expect_sub 'mnt: require an SSHFS filesystem' "$(cat "$STUBBIN/mnt.log")" '--types fuse.sshfs'
rm -f "$STUBBIN/mnt-ready"
out="$(export MNT_MOUNTED=0 MNT_SSHFS_RC=7; mntr start 2>&1)"; rc=$?
expect_rc 'mnt: SSHFS authentication failure is not reported as success' 7 "$rc"
expect_sub "mnt: failed startup logs" "$out" "mnt-start-"
expect_sub 'mnt: failed SSHFS points to backend log' "$out" 'mnt.log'
out="$(export MNT_MOUNTED=0; mntr status)"; rc=$?
expect_rc 'mnt: missing SSHFS returns failure' 1 "$rc"
expect_eq 'mnt: status reports missing mount' "$out" "not mounted: $STUBBIN/mnt"
out="$(export MNT_MOUNTED=1; mntr stop)"; rc=$?
expect_rc 'mnt: stop dispatch' 0 "$rc"
expect_sub 'mnt: direct fusermount invocation' "$(cat "$STUBBIN/mnt.log")" 'fusermount:'
out="$(export MNT_MOUNTED=1 MNT_FUSERMOUNT_RC=7; mntr stop 2>/dev/null)"; rc=$?
expect_rc 'mnt: stop preserves failure code' 7 "$rc"
out="$(mntr --help)"; rc=$?
expect_rc 'mnt: help succeeds' 0 "$rc"
expect_sub 'mnt: help documents entry' "$out" 'roam mnt'
out="$(mntr bogus 2>/dev/null)"; rc=$?
expect_rc 'mnt: reject unknown action' 1 "$rc"
out="$(mntr start extra 2>/dev/null)"; rc=$?
expect_rc 'mnt: reject extra arguments' 1 "$rc"
mkdir -p "$STUBBIN/no-tools"
out="$(export kernel=Linux; PATH="$STUBBIN/no-tools" ROAM_MNT_MOUNT_POINT="$STUBBIN/mnt" cmd_mnt status 2>&1)"; rc=$?
expect_rc 'mnt: missing findmnt tool fails' 1 "$rc"
expect_sub 'mnt: missing tool explains activation' "$out" 'roam switch'

finish_tests
