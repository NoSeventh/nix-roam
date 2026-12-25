#!/usr/bin/env bash
# Standalone benchmark for `roam doctor --safety` across expired snapshot counts.
set -euo pipefail
unset CDPATH
self_dir="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "${ROAM_TEST_REPO:-$self_dir/..}" && pwd)"
cli="$repo/packages/roam.sh"
[ -f "$cli" ] || { printf 'doctor-safety-bench: missing %s\n' "$cli" >&2; exit 1; }
# shellcheck source=/dev/null
source "$self_dir/fixture-helpers.sh"
runs="${ROAM_BENCH_RUNS-3}"
case "$runs" in '' | *[!0-9]* | 0* | ????*) echo 'ROAM_BENCH_RUNS must be 1-999 (no leading zeros)' >&2; exit 1 ;; esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "doctor-safety-bench: failed at line $LINENO" >&2' ERR
umask 077
export HOME="$work/home" XDG_STATE_HOME="$work/state" TZ=UTC0 LC_ALL=C
unset ROAM_LIB_DIR ROAM_MNT_MOUNT_POINT ROAM_MNT_STATE_DIR
cd "$work"

snaps="$XDG_STATE_HOME/nix-roam/snapshots"
mkdir -p "$HOME" "$work/tools" "$snaps" "$XDG_STATE_HOME/nix-roam/transactions"
fixture_stub "$work/tools/findmnt" <<'STUB'
[ "$*" = '-rn --nocanonicalize --output TARGET,FSTYPE' ] || exit 92
echo '/ ext4'
STUB
export PATH="$work/tools:$PATH"
host="$(fixture_host_target)"
head -c 4096 /dev/zero > "$work/blob"
digest="$(sha256sum < "$work/blob")"
digest="${digest%% *}"

now_ms() {
  local stamp
  stamp="$(date +%s%3N)" || return 1
  case "$stamp" in '' | *[!0-9]*) return 1 ;; esac
  printf '%s\n' "$stamp"
}

make_snapshot() {
  local id dir
  printf -v id '20200101-000000.%08d' "$1"
  dir="$snaps/$id"
  mkdir -p "$dir/files"
  cat -- "$work/blob" > "$dir/files/0"
  jq -n --arg host "$host" --arg home "$HOME" --argjson uid "$EUID" \
    --arg id "$id" --arg sha "$digest" '
    {version:1,kind:"snapshot",$id,created:"20200101-000000",$host,$home,$uid,
     generation:"-",purpose:"manual",
     files:[{path:".profile",scope:"home",type:"file",mode:"600",blob:0,sha256:$sha}]}
  ' > "$dir/manifest.json"
  fixture_write_sha256 "$dir/manifest.json" "$dir/manifest.sha256"
}
printf 'doctor-safety-bench: repo=%s runs=%d\n' "$repo" "$runs"
built=0
for n in 0 10 50 100; do
  while [ "$built" -lt "$n" ]; do
    built=$((built + 1))
    make_snapshot "$built"
  done
  want=0
  if [ "$n" -gt 10 ]; then want=$((n - 10)); fi
  for ((r = 1; r <= runs; r++)); do
    rc=0
    start="$(now_ms)"
    bash "$cli" doctor --safety > "$work/report" 2>&1 || rc=$?
    end="$(now_ms)"
    ms=$((end - start))
    [ "$ms" -ge 0 ] || { echo "clock moved backwards" >&2; exit 1; }
    if [ "$rc" -ne 0 ] || ! grep -qF '结果：0 项失败 /' "$work/report" ||
       ! grep -qF "日志 0  快照 $want  恢复记录 0  迁移备份 0" "$work/report"; then
      cat -- "$work/report" >&2
      printf 'doctor-safety-bench: check failed (n=%d run=%d rc=%d want=%d)\n' \
        "$n" "$r" "$rc" "$want" >&2
      exit 1
    fi
    if [ "$n" -gt 0 ]; then grep -Fq "备份完整性校验通过，快照 $n 份" "$work/report"; fi
    printf 'n=%-3d run=%d/%d ms=%d candidates=%d rc=%d\n' "$n" "$r" "$runs" "$ms" "$want" "$rc"
  done
done
