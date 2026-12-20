#!/usr/bin/env bash
# Never stat an existing mount, including autofs. Set the mode on creation
# only, so even an existing empty private directory retains its permissions.
set -eu
point="$1"
mounts="$("$2" -rn --nocanonicalize --output TARGET)"
if grep -Fxq -- "$point" <<< "$mounts"; then exit 0; fi
if [ -L "${point%/*}" ] || [ -L "$point" ]; then
  echo "保留符号链接，不创建挂载目录 $point" >&2
  exit 0
fi
if [ -d "$point" ]; then exit 0; fi
umask 077
mkdir -p "${point%/*}"
mkdir -m 0755 "$point"
