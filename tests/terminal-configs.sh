#!/usr/bin/env bash
# Exercise the installed configurations without a desktop session or activation.
set -euo pipefail
profile="${1:?expected a Home Manager generation with terminals enabled}"
bin="$profile/home-path/bin"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export HOME="$work" XDG_CONFIG_HOME="$profile/home-files/.config"
export XDG_CACHE_HOME="$work/cache" XDG_DATA_HOME="$work/data" XDG_STATE_HOME="$work/state"
unset DISPLAY WAYLAND_DISPLAY

"$bin/alacritty" migrate --dry-run --config-file "$XDG_CONFIG_HOME/alacritty/alacritty.toml" >/dev/null
# Ghostty reopens stderr and can truncate a redirected CI log. Give it a pipe.
"$bin/ghostty" +validate-config --config-file="$XDG_CONFIG_HOME/ghostty/config" 2>&1 | cat
"$bin/kitty" +runpy 'import os; from kitty.config import load_config; load_config(os.environ["XDG_CONFIG_HOME"] + "/kitty/kitty.conf")'
# Eager GPU enumeration used to crash even a headless show-keys invocation.
"$bin/wezterm" --config-file "$XDG_CONFIG_HOME/wezterm/wezterm.lua" show-keys >"$work/keys"
grep -E '^Leader: .*ALT.*CTRL.*Space' "$work/keys"
