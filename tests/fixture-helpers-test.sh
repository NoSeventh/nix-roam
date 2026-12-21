#!/usr/bin/env bash
# Lightweight checks for tests/fixture-helpers.sh source hygiene and behavior.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
helper="$repo/tests/fixture-helpers.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "fixture-helpers-test: failed at line $LINENO" >&2' ERR
count=0
ok() { count=$((count + 1)); }

# Sourcing must have zero side effects on files, env, cwd, shell flags, umask, or traps.
empty="$work/empty"
mkdir "$empty"
(
  HOME="$work/no-home"
  TMPDIR="$work/no-tmp"
  XDG_STATE_HOME="$work/no-state"
  export HOME TMPDIR XDG_STATE_HOME
  cd "$empty"
  umask 027
  # Reject even silent commands during source. Function definitions do not
  # trigger DEBUG. Keep errexit on for every independent assertion below.
  set -T
  trap 'if [ "${BASH_SOURCE[0]}" = "$helper" ]; then echo "unexpected command during source" >&2; exit 1; fi' DEBUG
  trap 'echo sentinel' EXIT
  before_opts="$-"
  before_shopt="$(shopt -p)"
  before_umask="$(umask)"
  trap -p > "$work/traps-before"
  before_cwd="$PWD"
  before_env="$HOME|$PATH|$TMPDIR|$XDG_STATE_HOME"
  # shellcheck source=/dev/null
  source "$helper" >"$work/source-out" 2>&1
  [ ! -s "$work/source-out" ]
  [ -z "$(ls -A "$empty")" ]
  [ ! -e "$HOME" ]
  [ ! -e "$TMPDIR" ]
  [ ! -e "$XDG_STATE_HOME" ]
  [ "$PWD" = "$before_cwd" ]
  [ "$-" = "$before_opts" ]
  [ "$(shopt -p)" = "$before_shopt" ]
  [ "$(umask)" = "$before_umask" ]
  trap -p > "$work/traps-after"
  cmp "$work/traps-before" "$work/traps-after"
  [ "$HOME|$PATH|$TMPDIR|$XDG_STATE_HOME" = "$before_env" ]
  trap - EXIT
)
ok

# shellcheck source=/dev/null
source "$helper"

# Target helper returns an explicit Linux output name.
target="$(fixture_host_target)"
case "$target" in
  x86_64-linux | aarch64-linux) ok ;;
  *) echo "unexpected target: $target" >&2; exit 1 ;;
esac

# Stubs use $BASH shebang and preserve special/space/Chinese paths safely.
special="$work/中文 dir & | tool"
mkdir "$special"
fixture_stub "$special/echo-ok" <<'STUB'
echo stub-ran
STUB
head -n 1 "$special/echo-ok" | grep -Fqx "#!$BASH"
[ "$("$special/echo-ok")" = stub-ran ]
ok

marker="$special/forbidden mark"
fixture_stub_forbidden "$special" "$marker" 88 fake-cmd
rc=0
"$special/fake-cmd" || rc=$?
[ "$rc" -eq 88 ]
[ -e "$marker" ]
ok

# Command library copy stays isolated from production and escapes special paths.
fake_repo="$work/fake repo"
mkdir -p "$fake_repo/packages/roam" "$fake_repo/modules"
touch "$fake_repo/flake.nix" "$fake_repo/flake.lock" "$fake_repo/modules/registry.json"
echo '{"username":"orig"}' > "$fake_repo/meta.json"
cat > "$fake_repo/packages/roam/sample.sh" <<'SAMPLE'
if [ "$EUID" != 0 ]; then echo nonroot; fi
echo /proc/self/mountinfo
echo /nix/store/pkg
echo /usr/sbin:/usr/bin:/sbin:/bin
SAMPLE
copy="$work/lib copy"
fixture_copy_roam_lib "$fake_repo" "$copy" \
  --mountinfo "$special/mountinfo" \
  --store "$special/store" \
  --host-path "$special/bin"
# Without --non-root, EUID check stays untouched.
# shellcheck disable=SC2016  # Match literal $EUID text in the generated fixture.
grep -Fq '"$EUID" != 0' "$copy/sample.sh"
grep -Fq "$special/mountinfo" "$copy/sample.sh"
grep -Fq "$special/store/pkg" "$copy/sample.sh"
grep -Fq "$special/bin" "$copy/sample.sh"
ok

fixture_copy_roam_lib "$fake_repo" "$work/lib-nonroot" --non-root
grep -Fq 'if [ 1 != 0 ]; then' "$work/lib-nonroot/sample.sh"
# shellcheck disable=SC2016  # Match literal $EUID text in the generated fixture.
grep -Fq '"$EUID" != 0' "$fake_repo/packages/roam/sample.sh"
ok

# Refusing to overwrite source directories and propagating errors.
if fixture_copy_roam_lib "$fake_repo" "$fake_repo/packages/roam" 2>/dev/null; then exit 1; fi
if fixture_copy_roam_lib "$fake_repo" "$work/bad-opt" --bogus 2>/dev/null; then exit 1; fi
if fixture_init_repo "$fake_repo" "$fake_repo" 2>/dev/null; then exit 1; fi
if fixture_copy_roam_lib "$fake_repo" "$work/nl" --mountinfo $'a\nb' 2>/dev/null; then exit 1; fi
ok

# An old directory may already contain links back to the source.
mkdir "$work/old"
echo untouched > "$work/sentinel"
for file in sample.sh flake.nix tool; do ln -s "$work/sentinel" "$work/old/$file"; done
if fixture_copy_roam_lib "$fake_repo" "$work/old" --non-root 2>/dev/null; then exit 1; fi
if fixture_init_repo "$fake_repo" "$work/old" --stub-flake 2>/dev/null; then exit 1; fi
if fixture_stub "$work/old/tool" </dev/null; then exit 1; fi
[ "$(cat "$work/sentinel")" = untouched ]
[ ! -x "$work/sentinel" ]
ok

# Repo initialization preserves source, keeps copies writable, and supports options.
chmod 444 "$fake_repo/flake.lock" "$fake_repo/packages/roam/sample.sh"
fixture_copy_roam_lib "$fake_repo" "$work/lib-plain"
[ -w "$work/lib-plain/sample.sh" ]
dest_repo="$work/dest repo"
fixture_init_repo "$fake_repo" "$dest_repo" --stub-flake --with-modules --current-user --home "$special"
[ -f "$dest_repo/flake.nix" ]
[ -f "$dest_repo/modules/registry.json" ]
[ "$(jq -r .username "$dest_repo/meta.json")" = "$(id -un)" ]
[ "$(jq -r .homeDirectory "$dest_repo/meta.json")" = "$special" ]
[ "$(jq -r .username "$fake_repo/meta.json")" = orig ]
dest_ro="$work/dest-readonly"
fixture_init_repo "$fake_repo" "$dest_ro"
[ -w "$dest_ro/flake.lock" ]
[ -w "$dest_ro/meta.json" ]
chmod 644 "$fake_repo/flake.lock" "$fake_repo/packages/roam/sample.sh"
ok

# SHA-256 helper and report assertions propagate failures.
printf 'hello\n' > "$special/data"
fixture_write_sha256 "$special/data" "$special/data.sha256"
[ "$(cat "$special/data.sha256")" = "$(sha256sum < "$special/data" | cut -d' ' -f1)" ]
ok

printf 'ok message\n' > "$work/report"
fixture_assert_report "$work/report" 0 0 'ok message' 'secret' "$work/missing-marker"
if fixture_assert_report "$work/report" 1 0 'ok message' 2>/dev/null; then exit 1; fi
if fixture_assert_report "$work/report" 0 0 'absent' 2>/dev/null; then exit 1; fi
if fixture_assert_report "$work/report" 0 0 'ok message' 'ok' 2>/dev/null; then exit 1; fi
if fixture_assert_report "$work/report" 0 0 'ok message' '' "$marker" 2>/dev/null; then exit 1; fi
ok
(
  # shellcheck disable=SC2329  # Called by fixture_assert_report.
  grep() { if [ "$3" = secret ]; then return 2; fi; command grep "$@"; }
  if fixture_assert_report "$work/report" 0 0 'ok message' 'secret'; then exit 1; fi
)
ok

echo "fixture-helpers-test: $count passed, 0 failed"
