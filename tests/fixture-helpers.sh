#!/usr/bin/env bash
# Shared source-only test helpers for isolated fixture setup and assertions.
# Sourcing this file only defines fixture_* functions: no directory/file writes,
# no environment/cwd/shell-option/umask/trap changes, no production sourcing,
# and no output. Bash 3.2 compatible; no eval or arbitrary command execution.

# Print the standalone Linux target name for the current host architecture.
fixture_host_target() {
  local host
  host="$(uname -m)-linux" || return 1
  if [ "$host" = arm64-linux ]; then host=aarch64-linux; fi
  printf '%s\n' "$host"
}

# Resolve an existing directory path without changing the caller's cwd or CDPATH.
fixture_realpath_dir() {
  [ -n "${1:-}" ] && [ -d "$1" ] || return 1
  (
    unset CDPATH
    cd -- "$1" && pwd -P
  )
}

# Escape a single-line replacement string for sed commands using '|' delimiter.
fixture_escape_sed() {
  case "${1:-}" in
    *$'\n'*)
      printf 'fixture: replacement path must not contain newlines\n' >&2
      return 1
      ;;
  esac
  printf '%s\n' "$1" | sed 's/[\\&|]/\\&/g'
}

# Copy packages/roam/*.sh into an isolated directory, applying only explicitly
# requested substitutions. Never defaults to disabling any guard.
# Usage: fixture_copy_roam_lib <repo> <dest> [--non-root] [--mountinfo <path>]
#        [--store <path>] [--host-path <path>]
fixture_copy_roam_lib() {
  local repo="${1:-}" dest="${2:-}" src_lib file esc copied=0
  local non_root=0 mountinfo='' store='' host_path=''
  local -a sed_args
  shift 2 || return 1
  [ -n "$repo" ] && [ -n "$dest" ] || {
    printf 'fixture_copy_roam_lib: repo and dest are required\n' >&2
    return 1
  }
  src_lib="$repo/packages/roam"
  [ -d "$src_lib" ] || {
    printf 'fixture_copy_roam_lib: missing %s\n' "$src_lib" >&2
    return 1
  }
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --non-root) non_root=1; shift ;;
      --mountinfo) [ "$#" -ge 2 ] || return 1; mountinfo="$2"; shift 2 ;;
      --store) [ "$#" -ge 2 ] || return 1; store="$2"; shift 2 ;;
      --host-path) [ "$#" -ge 2 ] || return 1; host_path="$2"; shift 2 ;;
      *)
        printf 'fixture_copy_roam_lib: unknown option: %s\n' "$1" >&2
        return 1
        ;;
    esac
  done
  if [ -d "$dest" ] && [ "$(fixture_realpath_dir "$dest")" = "$(fixture_realpath_dir "$src_lib")" ]; then
    printf 'fixture_copy_roam_lib: refusing to overwrite source library\n' >&2
    return 1
  fi
  sed_args=()
  if [ -n "$mountinfo" ]; then
    esc="$(fixture_escape_sed "$mountinfo")" || return 1
    sed_args+=(-e "s|/proc/self/mountinfo|$esc|g")
  fi
  if [ -n "$store" ]; then
    store="${store%/}/"
    esc="$(fixture_escape_sed "$store")" || return 1
    sed_args+=(-e "s|/nix/store/|$esc|g")
  fi
  if [ -n "$host_path" ]; then
    esc="$(fixture_escape_sed "$host_path")" || return 1
    sed_args+=(-e "s|/usr/sbin:/usr/bin:/sbin:/bin|$esc|g")
  fi
  if [ "$non_root" -eq 1 ]; then
    # shellcheck disable=SC2016  # Replace the literal EUID check in the test copy.
    sed_args+=(-e 's/"$EUID" != 0/1 != 0/')
  fi
  mkdir -p -- "$dest" || return 1
  for file in "$src_lib"/*.sh; do
    [ -f "$file" ] || continue
    if [ "${#sed_args[@]}" -gt 0 ]; then
      sed "${sed_args[@]}" "$file" > "$dest/${file##*/}" || return 1
    else
      cat -- "$file" > "$dest/${file##*/}" || return 1
    fi
    copied=1
  done
  [ "$copied" -eq 1 ] || {
    printf 'fixture_copy_roam_lib: no scripts found in %s\n' "$src_lib" >&2
    return 1
  }
}

# Initialize a minimal disposable checkout without touching the source repo.
# Usage: fixture_init_repo <src_repo> <dest_repo> [--stub-flake] [--with-modules]
#        [--current-user] [--home <dir>]
fixture_init_repo() {
  local src="${1:-}" dest="${2:-}" stub_flake=0 with_modules=0 current_user=0 home_dir='' user
  shift 2 || return 1
  [ -n "$src" ] && [ -n "$dest" ] || {
    printf 'fixture_init_repo: src and dest are required\n' >&2
    return 1
  }
  [ -d "$src" ] || {
    printf 'fixture_init_repo: missing %s\n' "$src" >&2
    return 1
  }
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --stub-flake) stub_flake=1; shift ;;
      --with-modules) with_modules=1; shift ;;
      --current-user) current_user=1; shift ;;
      --home) [ "$#" -ge 2 ] || return 1; home_dir="$2"; shift 2 ;;
      *)
        printf 'fixture_init_repo: unknown option: %s\n' "$1" >&2
        return 1
        ;;
    esac
  done
  if [ -d "$dest" ] && [ "$(fixture_realpath_dir "$dest")" = "$(fixture_realpath_dir "$src")" ]; then
    printf 'fixture_init_repo: refusing to overwrite source repository\n' >&2
    return 1
  fi
  mkdir -p -- "$dest" || return 1
  if [ "$stub_flake" -eq 1 ]; then
    : > "$dest/flake.nix" || return 1
    : > "$dest/flake.lock" || return 1
  else
    cat -- "$src/flake.nix" > "$dest/flake.nix" || return 1
    cat -- "$src/flake.lock" > "$dest/flake.lock" || return 1
  fi
  if [ "$with_modules" -eq 1 ]; then
    mkdir -p -- "$dest/modules" || return 1
    cat -- "$src/modules/registry.json" > "$dest/modules/registry.json" || return 1
  fi
  if [ "$current_user" -eq 1 ] && [ -n "$home_dir" ]; then
    user="$(id -un)" || return 1
    jq --arg user "$user" --arg home "$home_dir" \
      '.username=$user | .homeDirectory=$home' "$src/meta.json" > "$dest/meta.json" || return 1
  elif [ "$current_user" -eq 1 ]; then
    user="$(id -un)" || return 1
    jq --arg user "$user" '.username=$user' "$src/meta.json" > "$dest/meta.json" || return 1
  elif [ -n "$home_dir" ]; then
    jq --arg home "$home_dir" '.homeDirectory=$home' "$src/meta.json" > "$dest/meta.json" || return 1
  else
    cat -- "$src/meta.json" > "$dest/meta.json" || return 1
  fi
}

# Write an executable stub script using $BASH as its shebang from stdin.
# Leaves shell options to the caller's stub body.
fixture_stub() {
  local target="${1:-}"
  [ -n "$target" ] || {
    printf 'fixture_stub: target path is required\n' >&2
    return 1
  }
  {
    printf '#!%s\n' "$BASH"
    cat
  } > "$target" || return 1
  chmod +x -- "$target"
}

# Create executable stubs that record a forbidden call marker and exit non-zero.
# Usage: fixture_stub_forbidden <dir> <marker_path> <exit_code> <tool...>
fixture_stub_forbidden() {
  local dir="${1:-}" marker="${2:-}" code="${3:-}" tool quoted_marker
  shift 3 || return 1
  [ -n "$dir" ] && [ -n "$marker" ] && [ -n "$code" ] || return 1
  case "$code" in '' | *[!0-9]*) return 1 ;; esac
  [ "$#" -gt 0 ] || return 1
  printf -v quoted_marker '%q' "$marker"
  for tool in "$@"; do
    fixture_stub "$dir/$tool" <<EOF || return 1
touch -- $quoted_marker
exit $code
EOF
  done
}

# Write the lowercase hex SHA-256 digest of file $1 to file $2.
fixture_write_sha256() {
  local sum
  [ -n "${1:-}" ] && [ -n "${2:-}" ] || return 1
  sum="$(sha256sum < "$1")" || return 1
  printf '%s\n' "${sum%% *}" > "$2"
}

# Verify a captured command report: forbidden marker absence, optional canary
# leak absence, expected exit code, and required fixed-string substring.
# Usage: fixture_assert_report <report> <expected_rc> <actual_rc> <msg> [canary] [forbidden]
fixture_assert_report() {
  local report="${1:-}" expected_rc="${2:-}" actual_rc="${3:-}" msg="${4-}"
  local canary="${5:-}" forbidden="${6:-}"
  if [ -n "$forbidden" ] && [ -e "$forbidden" ]; then
    printf 'fixture: forbidden marker exists: %s\n' "$forbidden" >&2
    return 1
  fi
  if [ -n "$canary" ] && grep -qF -- "$canary" "$report"; then
    printf 'fixture: private fixture disclosed in %s\n' "$report" >&2
    return 1
  fi
  if [ "$actual_rc" != "$expected_rc" ] || ! grep -qF -- "$msg" "$report"; then
    cat -- "$report" >&2
    printf 'expected rc=%s containing [%s], got rc=%s\n' "$expected_rc" "$msg" "$actual_rc" >&2
    return 1
  fi
}
