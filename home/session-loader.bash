#!/usr/bin/env bash
# Called by HM for each shell. A native rc file may be intentionally shared.
# Only append to an owned regular file, never through a linked directory.
set -eu
umask 077
case "$1" in
  bash) file="$HOME/.bashrc" ;;
  zsh) file="$HOME/.zshrc" ;;
  fish) file="$HOME/.config/fish/config.fish" ;;
  *) exit 2 ;;
esac
skip() { echo "  保留 $file，未追加 $1 会话加载段" >&2; exit 0; }
parent="${file%/*}"
while [ "$parent" != / ] && [ -n "$parent" ]; do
  if [ -L "$parent" ]; then skip "$1"; fi
  parent="${parent%/*}"
done
if [ -L "$file" ]; then skip "$1"; fi
if [ -e "$file" ]; then
  [ -f "$file" ] && [ -O "$file" ] && [ -r "$file" ] && [ -w "$file" ] &&
    [ "$(stat -c %h "$file")" = 1 ] || skip "$1"
  if [ "$1" = bash ]; then
    if grep -qF 'nix-roam/bashrc' "$file"; then exit 0; else
      [ "$?" = 1 ] || skip "$1"
    fi
    if grep -qFx '# >>> nix-roam session >>>' "$file"; then exit 0; else
      [ "$?" = 1 ] || skip "$1"
    fi
  elif grep -qF 'hm-session-vars.sh' "$file"; then exit 0; else
    [ "$?" = 1 ] || skip "$1"
  fi
else
  if [ "$1" != bash ]; then
    [[ "${SHELL:-}" = *"$1" ]] || exit 0
  fi
  mkdir -p "${file%/*}" || skip "$1"
  set -C
  : > "$file" || skip "$1"
fi

# Keep literal bytes in sync with the uninstall matcher.
if [ "$1" = bash ]; then
  cat >> "$file" <<'BASHRC' || skip "$1"

# >>> nix-roam session >>>
if [ -f "$HOME/.config/nix-roam/bashrc" ] && [ -r "$HOME/.config/nix-roam/bashrc" ]; then
  . "$HOME/.config/nix-roam/bashrc"
fi
# <<< nix-roam session <<<
BASHRC
elif [ "$1" = zsh ]; then
  cat >> "$file" <<'ZSH' || skip "$1"

# >>> nix-roam session >>>
if [ -f "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then
  . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
fi
# <<< nix-roam session <<<
ZSH
else
  cat >> "$file" <<'FISH' || skip "$1"

# >>> nix-roam session >>>
if type -q bass
  bass source $HOME/.nix-profile/etc/profile.d/hm-session-vars.sh
else
  fish_add_path -g $HOME/.nix-profile/bin
end
# <<< nix-roam session <<<
FISH
fi
echo "  $file: 已追加 Home Manager 会话环境加载（其余内容未改动）"
