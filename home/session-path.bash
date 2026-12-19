#!/usr/bin/env bash
# Sourced by Bash. Move only the managed block, preserving inherited project
# prefixes (nix develop, virtualenv, etc.) and the order of host directories.
nix_roam_order_path() {
  local IFS=:
  local entry managed="$*" rest="${PATH-}:" inserted=false
  local -a paths=()
  while [ -n "$rest" ]; do
    entry=${rest%%:*}
    rest=${rest#*:}
    case ":$managed:" in *":$entry:"*) continue ;; esac
    case "$entry" in
      /usr/local/bin|/usr/local/sbin|/usr/bin|/usr/sbin|/bin|/sbin)
        if [ "$inserted" = false ]; then
          paths+=("$managed")
          inserted=true
        fi ;;
    esac
    paths+=("$entry")
  done
  if [ "$inserted" = false ]; then paths+=("$managed"); fi
  export PATH="${paths[*]}"
}
