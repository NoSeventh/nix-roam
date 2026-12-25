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
    (c.programs.bash.shellAliases ? root)
  ]'
}
integrations | jq -e 'all(.[]; . == false)'
if [ "${1:-}" = --build ]; then
  base="$(nix build --no-link --print-out-paths "$output.activationPackage")"
  bash tests/profile-tools.sh "$base"
  for cmd in gcc g++ gdb cmake ninja make pkg-config uv git nvim roam; do
    test -x "$base/home-path/bin/$cmd"
  done
  for cmd in valgrind root lean go cargo rustc node npm npx typst pandoc codex opencode ffmpeg mpv adb xelatex; do
    if [ -e "$base/home-path/bin/$cmd" ]; then
      echo "Unexpected default tool: $cmd" >&2
      exit 1
    fi
  done
fi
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
reject '{"modules":[],"layout":"unknown"}' 'layout 未知'

modules="$(jq -er '.modules[].name' modules/registry.json)"
for name in $modules; do
  echo "Checking $name"
  jq -cn --arg name "$name" '{modules:[$name],host:"x86_64-linux"}' >"$file"
  nix eval --json "$output" --apply 'h: {
    drv = h.activationPackage.drvPath;
    selected = h.config.roam.selectedModules;
    rootAlias = h.config.programs.bash.shellAliases ? root;
    android = h.config.home.sessionVariables ? ANDROID_HOME;
    packages = map (p: p.name) h.config.home.packages;
  }' | jq -er --arg name "$name" '
    def haspkg($re): any(.packages[]; test($re));
    select(.selected == [$name] and .rootAlias == ($name == "science")
      and .android == ($name == "android")
      and (haspkg("^lean4-") == ($name == "science"))
      and (haspkg("^valgrind-") == ($name == "cpp"))
      and (haspkg("^cargo-") == ($name == "rust"))
      and (haspkg("^go-[0-9]") == ($name == "go"))
      and (haspkg("^nodejs-[0-9]") == ($name == "node"))
      and (haspkg("^typst-") == ($name == "writing"))
      and (haspkg("^texlive-.*-env$") == ($name == "latex"))
      and (haspkg("^freecad-") == ($name == "engineering"))
      and (haspkg("^blender-") == ($name == "creative"))
      and (haspkg("^opencode-[0-9]") == ($name == "agents" or $name == "agents-cli"))
      and (haspkg("^yt-dlp-") == ($name == "media" or $name == "media-cli")))
    | .drv'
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
  for cmd in root lean valgrind cargo rustc go node npm npx typst pandoc opencode ffmpeg mpv adb pdflatex xelatex latexmk; do
    test -x "$bin/$cmd"
  done
  (
    export HOME="$work/tex-test" PATH="$bin:$PATH"
    mkdir -p "$HOME"
    cd "$HOME"
    printf '%s\n' '\documentclass{article}\begin{document}Test.\end{document}' > smoke.tex
    pdflatex -halt-on-error -interaction=batchmode smoke.tex
    test -s smoke.pdf
    xelatex -jobname=xe -halt-on-error -interaction=batchmode smoke.tex
    test -s xe.pdf
  )
  bash tests/terminal-configs.sh "$profile"
fi
