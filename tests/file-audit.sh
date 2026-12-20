#!/usr/bin/env bash
# Only source in disposable homes. Store manifests outside HOME. No traversal
# through links, no reads of device files or FIFOs. Use C locale for sort/comm.
audit_begin() {
  audit_dir="$(mktemp -d "${1:?audit scratch directory}/audit.XXXXXXXX")"
  [[ "$audit_dir/" != "$HOME/"* && -d "$HOME" && ! -L "$HOME" ]] || return 1
  audit_snapshot > "$audit_dir/before"
}

audit_snapshot() (
  set -eo pipefail
  export LC_ALL=C
  cd "$HOME"
  {
    find . -xdev -printf '%P\0%y %m %U %G %n\0%l\0' |
      while IFS= read -r -d '' path && IFS= read -r -d '' meta && IFS= read -r -d '' link; do
        printf '%q\t%s %q\n' "${path:-.}" "$meta" "$link"
      done || exit 1
    find . -xdev -type f -exec sha256sum -z -- {} + |
      while IFS= read -r -d '' row; do
        printf '%q\t%s\n' "${row:68}" "${row:0:64}"
      done
  } | sort
)

# Arguments after the label are the only allowed path patterns for this step.
audit_end() {
  local label="$1" path line pattern ok bad=0
  shift
  audit_snapshot > "$audit_dir/after" || return 1
  LC_ALL=C comm -3 "$audit_dir/before" "$audit_dir/after" > "$audit_dir/changes" || return 1
  while IFS= read -r line; do
    line="${line#$'\t'}"
    path="${line%%$'\t'*}"
    ok=false
    for pattern in "$@"; do
      # shellcheck disable=SC2053  # The caller supplies shell patterns.
      if [[ "$path" = $pattern ]]; then ok=true; break; fi
    done
    if [ "$ok" = false ]; then
      printf 'audit %s: unexpected change to %s\n' "$label" "$path" >&2
      bad=1
    fi
  done < "$audit_dir/changes"
  [ "$bad" = 0 ]
}
