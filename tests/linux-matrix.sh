#!/usr/bin/env bash
# Integration test for a Git snapshot. Never overwrite the checkout's local selection.
set -euo pipefail
case "${1:-}" in
  ''|--build) ;;
  *) echo 'usage: bash tests/linux-matrix.sh [--build]' >&2; exit 2 ;;
esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git archive HEAD | tar -x -C "$work"
cd "$work"
file=local.x86_64-linux.json
output='path:./.#homeConfigurations.x86_64-linux'
selection="$output.config.roam.selectedModules"
nix eval --json "$selection" | jq -e '. == []'
integrations() {
  nix eval --json "$output.config" --apply 'c: [
    c.i18n.inputMethod.enable
    c.programs.alacritty.enable
    c.programs.ghostty.enable
    (c.home.file ? ".config/kitty")
    (c.home.file ? ".config/wezterm")
    (c.home.sessionVariables ? ANDROID_HOME)
    (c.home.activation ? createMntMountPoint)
  ]'
}
integrations | jq -e 'all(.[]; . == false)'
reject() {
  printf '%s\n' "$1" >"$file"
  if nix eval --json "$selection" > /dev/null 2>"$work/error.log"; then
    echo "Unexpectedly accepted $1" >&2
    exit 1
  fi
  grep -F "$2" "$work/error.log"
  rm -f "$work/error.log"
}
reject '{"host":"aarch64-linux","modules":[]}' 'host 与输出'
reject '{"modules":["not-registered"]}' '不在注册表'
reject '{"modules":"dev"}' '模块名数组'

modules="$(jq -er '.modules[].name' modules/registry.json)"
for name in $modules; do
  echo "Checking $name"
  jq -cn --arg name "$name" '{modules:[$name],host:"x86_64-linux"}' >"$file"
  nix eval --raw "$output.activationPackage.drvPath"
  echo
done
jq '{host:"x86_64-linux",modules:[.modules[].name]}' modules/registry.json >"$file"
nix eval --json "$selection" | jq -e --slurpfile expected "$file" '. == $expected[0].modules'
integrations | jq -e 'all(.[]; . == true)'
nix eval --raw "$output.activationPackage.drvPath"
echo
if [ "${1:-}" = --build ]; then
  profile="$(nix build --no-link --print-out-paths "$output.activationPackage")"
  bin="$profile/home-path/bin"
  for name in vi vim; do
    test "$bin/$name" -ef "$bin/nvim"
  done
  "$bin/vim-classic" --version | grep '^VIM - Vi IMproved'
  test -x "$bin/vimdiff"
  bash tests/terminal-configs.sh "$profile"
fi
