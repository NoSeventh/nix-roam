#!/usr/bin/env bash
# Only definitions. The caller is a disconnected Bubblewrap sandbox with
# a disposable HOME and store. No test-only switches in production code.
# shellcheck disable=SC2154,SC2016,SC2329

# Start without profile tools, inherited HM state, login hooks or a cached PATH.
fixture_shells() {
  local pkg outputs
  outputs="$(nixcmd build --no-link --no-update-lock-file --print-out-paths --inputs-from . \
    "nixpkgs-stable#legacyPackages.$arch.zsh^out" "nixpkgs-stable#legacyPackages.$arch.fish^out")"
  for pkg in $outputs; do
    if [ -x "$pkg/bin/zsh" ]; then zsh="$pkg/bin/zsh"; fi
    if [ -x "$pkg/bin/fish" ]; then fish="$pkg/bin/fish"; fi
  done
  test -x "$zsh" && test -x "$fish"
}

fresh_login() {
  local shell="$1" mode="$2" script="$3"
  env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" TERM=dumb LANG=C.UTF-8 \
    SHELL="$shell" PATH=/usr/bin:/bin "$shell" "$mode" "$script"
}

login_snapshot() {
  fresh_login /bin/bash -lc '
    test "$FIXTURE_RC" = bash && test -z "${__HM_SESS_VARS_SOURCED-}" || exit 1
    command -v roam && exit 1
    command -v bash && command -v nix && nix --version || exit 1
    printf "%s\n" "$PATH"'
  fresh_login "$zsh" -ilc '
    test "$FIXTURE_RC" = zsh && test -z "${__HM_SESS_VARS_SOURCED-}" || exit 1
    command -v roam && exit 1
    command -v bash || exit 1
    command -v nix || echo no-nix
    printf "%s\n" "$PATH"'
  fresh_login "$fish" -ilc '
    test "$FIXTURE_RC" = fish; or exit 1
    set -q __HM_SESS_VARS_SOURCED; and exit 1
    command -q roam; and exit 1
    command -s bash; or exit 1
    command -s nix; or echo no-nix
    string join : $PATH'
}

active_logins() {
  fresh_login /bin/bash -lc 'command -v roam && command -v nix && nix --version'
  fresh_login "$zsh" -ilc 'test "$FIXTURE_RC" = zsh && test -n "$__HM_SESS_VARS_SOURCED" && command -v roam && command -v nix'
  fresh_login "$fish" -ilc 'test "$FIXTURE_RC" = fish; and command -s roam; and command -s nix'
}

native_files() (
  cd "$HOME" || exit 1
  for name in .bashrc .bash_profile .profile .gitconfig .config/git/config .ssh/config .config/nix/nix.conf .config/fish/config.fish; do
    test ! -L "$name"
    stat -c '%n %a %u %g %h' "$name"
    sha256sum "$name"
  done
)

# Simulate a process failure after the actual profile change. The next
# invocation has no nix-roam, jq or Nix profile directory on PATH.
interrupted_removal() (
  local rc=0
  nix() {
    command nix "$@" || return 1
    if [[ "$*" = *"profile remove"* ]]; then return 78; fi
  }
  export -f nix
  bash packages/roam.sh uninstall --yes || rc=$?
  unset -f nix
  test "$rc" = 78
  test ! -e "$HOME/.nix-profile/bin/roam"
  test -L "$HOME/.profile"
  test -L "$HOME/.config/nix-roam/bashrc"
  test -d "$state/transactions/uninstall.pending"
  PATH="$generation/home-path/bin:$PATH" bash packages/roam.sh prune --snapshots --list >/tmp/pending-refs
  grep -q "引用 pre-uninstall " /tmp/pending-refs
  if PATH=/usr/bin:/bin /bin/bash packages/roam.sh doctor --safety > /tmp/pending; then exit 1; fi
  grep -q "uninstall --resume --dry-run" /tmp/pending
  PATH=/usr/bin:/bin /bin/bash packages/roam.sh uninstall --resume --dry-run
  test -L "$HOME/.profile"
  test -L "$HOME/.config/nix-roam/bashrc"
  PATH=/usr/bin:/bin /bin/bash packages/roam.sh uninstall --resume --yes
  test ! -e "$state/transactions/uninstall.pending"
)

legacy_case() {
  local generation="$1"
  if [ -z "$generation" ]; then
    generation="$(nixcmd build --no-link --print-out-paths ".#homeConfigurations.$arch.activationPackage")"
  fi
  export NIX_CONFIG='experimental-features = nix-command flakes'
  mkdir -p "$HOME/.config/fish"
  echo '#legacy' > "$HOME/.zshrc"
  echo '#fish' > "$HOME/.config/fish/config.fish"
  echo '#candidate' > "$HOME/.bashrc.bak-20260102-123456"
  "$generation/activate"
  export PATH="$HOME/.nix-profile/bin:/usr/bin:/bin"
  if bash packages/roam.sh uninstall --yes; then exit 1; fi
  bash packages/roam.sh doctor --safety > /tmp/legacy
  grep -q "backup --adopt --dry-run" /tmp/legacy
  bash packages/roam.sh backup --adopt --dry-run
  test ! -e "$state/installation.json"
  bash packages/roam.sh backup --adopt
  bash packages/roam.sh backup --adopt
  test ! -e "$state/baseline"
  bash packages/roam.sh doctor --safety > /tmp/adopted
  grep -q "已接管旧安装" /tmp/adopted
  test "$(bash packages/roam.sh backup --list | wc -l)" = 1
  bash packages/roam.sh uninstall --dry-run
  interrupted_removal
  hash -r
  test ! -L "$HOME/.bashrc" && test -f "$HOME/.bashrc"
  test "$(grep -c '# >>> nix-roam session >>>' "$HOME/.bashrc")" = 0
  test ! -e "$HOME/.config/nix-roam/bashrc" && test ! -L "$HOME/.config/nix-roam/bashrc"
  grep -qx '#candidate' "$HOME/.bashrc.bak-20260102-123456"
  printf '#legacy\n' | cmp - "$HOME/.zshrc"
  printf '#fish\n' | cmp - "$HOME/.config/fish/config.fish"
  nix --version
}

empty_case() {
  # The store and Nix CLI are already available. No native rc or selection.
  bash bootstrap/bootstrap.sh </dev/null
  export PATH="$HOME/.nix-profile/bin:/usr/bin:/bin"
  test ! -e "local.$arch.json"
  test ! -e "$HOME/.zshrc"
  test ! -e "$HOME/.config/fish/config.fish"
  fresh_login /bin/bash -lc 'command -v roam && command -v nix'
  roam uninstall --yes
  hash -r
  for name in .bash_profile .profile .zshrc .gitconfig .config/git/config .ssh/config .config/fish/config.fish .config/nix/nix.conf .config/nix-roam/bashrc; do
    if [ -e "$HOME/$name" ] || [ -L "$HOME/$name" ]; then echo "residual file: $name"; exit 1; fi
  done
  test ! -L "$HOME/.bashrc" && test -f "$HOME/.bashrc"
  test ! -s "$HOME/.bashrc"
  fresh_login /bin/bash -lc 'command -v bash && ! command -v roam'
  "$HOME/.nix-profile/bin/nix" --version
}

storage_case() {
  # tmpfs is capped at one MiB. Never fill the caller's filesystem.
  test "$(stat -f -c %T /tmp/limited)" = tmpfs
  test "$(( $(stat -f -c %S /tmp/limited) * $(stat -f -c %b /tmp/limited) ))" -le 1048576
  head -c 2097152 /dev/zero > "$HOME/.bashrc"
  sha256sum "$HOME/.bashrc" >/tmp/before
  local dest id
  for dest in /tmp/readonly /tmp/limited; do
    if XDG_STATE_HOME="$dest" bash packages/roam.sh backup >/tmp/report 2>&1; then exit 1; fi
    if [ "$dest" = /tmp/limited ]; then
      grep -q 'No space left on device' /tmp/report
    else
      grep -q 'Read-only file system' /tmp/report
    fi
    test ! -e "$dest/nix-roam/transactions/writer.lock"
    test -z "$(ls -A "$dest/nix-roam/snapshots" 2>/dev/null || true)"
    sha256sum -c /tmp/before
  done

  # Keep transactions on a healthy filesystem and fill only the destination.
  test "$(stat -f -c %T /tmp/target)" = tmpfs
  export HOME=/tmp/target XDG_STATE_HOME=/tmp/state
  head -c 131072 /dev/zero > "$HOME/.bashrc"
  sha256sum "$HOME/.bashrc" > /tmp/expected
  bash packages/roam.sh backup
  id="$(bash packages/roam.sh backup --list | cut -f1)"
  echo keep > "$HOME/.bashrc"
  if head -c 1048576 /dev/zero > "$HOME/fill" 2>/tmp/fill-error; then exit 1; fi
  grep -q 'No space left on device' /tmp/fill-error
  if bash packages/roam.sh restore "$id" --replace .bashrc --yes >/tmp/report 2>&1; then exit 1; fi
  grep -q 'No space left on device' /tmp/report
  grep -qx keep "$HOME/.bashrc"
  test -d "$XDG_STATE_HOME/nix-roam/transactions/restore.pending"
  test ! -e "$XDG_STATE_HOME/nix-roam/transactions/writer.lock"
  unlink "$HOME/fill"
  bash packages/roam.sh restore --resume --dry-run
  grep -qx keep "$HOME/.bashrc"
  bash packages/roam.sh restore --resume --yes
  sha256sum -c /tmp/expected
  bash packages/roam.sh backup --verify
}

# A different real HM configuration from the same locked inputs. This flake
# is built only inside the temporary overlay and never becomes a repo input.
foreign_case() {
  local prior number current before
  export NIX_CONFIG='experimental-features = nix-command flakes'
  mkdir /tmp/prior
  cat > /tmp/prior/flake.nix <<NIX
{
  inputs.roam.url = "path:$PWD";
  outputs = { self, roam }: {
    prior = (roam.inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = roam.inputs.nixpkgs.legacyPackages.$arch;
      modules = [{
        home.username = "$USER";
        home.homeDirectory = "$HOME";
        home.stateVersion = "26.11";
        home.file.".prior-hm".text = "independent";
      }];
    }).activationPackage;
  };
}
NIX
  prior="$(nixcmd build --no-link --print-out-paths /tmp/prior#prior)"
  "$prior/activate"
  current="$HOME/.local/state/home-manager/gcroots/current-home"
  test "$(readlink -f "$current")" = "$prior"
  number="$(readlink "$HOME/.local/state/nix/profiles/home-manager")"
  number="${number#home-manager-}"
  number="${number%-link}"
  [[ "$number" =~ ^[0-9]+$ ]]
  bash bootstrap/bootstrap.sh </dev/null
  export PATH="$HOME/.nix-profile/bin:/usr/bin:/bin"
  before="$(readlink -f "$current")"
  test "$before" != "$prior"
  if roam uninstall --yes > /tmp/refusal 2>&1; then exit 1; fi
  grep -Fq "roam rollback $number" /tmp/refusal
  test "$(readlink -f "$current")" = "$before"
  test ! -e "$state/transactions/uninstall.pending"
  roam rollback "$number" --yes
  hash -r
  test "$(readlink -f "$current")" = "$prior"
  if /bin/bash packages/roam.sh uninstall --yes; then exit 1; fi
  test "$(readlink -f "$current")" = "$prior"
  grep -qx independent "$HOME/.prior-hm"
  grep -qx keep "$HOME/.nix-profile/share/unrelated"
}
