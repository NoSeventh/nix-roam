# AGENTS.md

## Scope and host detection

`master` provides standalone Nix + Home Manager for Linux desktops and WSL2.
The frozen `archive/multi-platform` branch at `d4e6df9` retains the earlier
NixOS and macOS configurations. Keep system services, drivers, display sessions,
and hardware configuration with the native distribution.

Inspect `/etc/os-release`, `uname -a`, and whether `/etc/NIXOS` exists before
host-specific diagnosis, edits, builds, or activation. State the detected mode.
Do not infer it from cwd, hostname, flake outputs, or `/run/current-system`.
Bootstrap supports ordinary Linux and WSL2. Never bootstrap a NixOS host from
this branch. Flake targets are explicit `homeConfigurations.x86_64-linux` and
`homeConfigurations.aarch64-linux`. Never use `--impure`, environment variables,
or the evaluation host to choose an evaluation target.

README covers usage, this file records standing rules, and `docs/` explains
mechanisms and history. Keep these aligned with implementation. Dated checks
belong in [docs/VALIDATION.md](docs/VALIDATION.md).

## Install, operate and validate

- Fresh machines use `bash bootstrap/bootstrap.sh` for installation and first
  activation. Keep the local and remote `bootstrap/linux.sh` entries working.
  Local `--check` must avoid downloads, Nix execution, sudo and writes.
  Routine changes use `roam switch` or
  `home-manager switch --flake path:./.#x86_64-linux` (ARM `aarch64-linux`).
- `roam` is the maintenance entry. Do not restore `hms` or `nrs` aliases.
  Keep the login-user guard before `nh home switch --diff always --configuration <system> path:./.`.
  Commands touching the repository require its root. `rollback`, `gc`, `prune`, `mnt`,
  `info`, `native`, `doctor --path`, `doctor --safety`, `backup --list`, `backup --verify` and
  `restore --list` work outside it. Native commands use
  host bin/sbin directories and a fresh environment. Never execute inspected
  programs in `doctor --path`. See [docs/roam.md](docs/roam.md).
- Build without activation using `nix build --no-link path:./.#homeConfigurations.x86_64-linux.activationPackage`
  or the matching ARM output. Use bare `.#` for tracked defaults and `path:./.`
  for local selections. `nix run` on the activation package activates it.
- Update inputs with `nix flake update` or `roam update`. Review and commit
  `flake.lock` after validating affected targets. `nix-channel --update` leaves
  the lock unchanged.
- Keep [prune](docs/roam.md#历史数据与日志清理) read-only by default.
  Only explicit `--logs` may remove eligible top-level run logs. Keep
  [`--snapshots`](docs/backup.md#快照保留与清理) separate. Only prune expired,
  verified, unreferenced snapshots with a known purpose beyond the per-class
  minimum. Protect baseline, adopted and legacy snapshots, all live references,
  uninstall archives, backend files and locks. Only `--transactions` can expire
  verified completed or cancelled restore journals. Preserve snapshots until
  a separate explicit cleanup. Limit `--migrations` to old per-architecture
  selection copies. Keep [history guards](docs/host-safety.md#恢复记录与迁移备份删除保护)
  and read-only `doctor --safety` counts aligned with the same retention plans.
  Confirm, take the shared lock, compare the plan and recheck each file. Exercise
  deletion only in disposable state. Skip redundant SSHFS startup logs
  for existing mounts without touching the mount point.
- Manual `roam gc` defaults to 14 days. System/root cleanup requires explicit
  `--system` on a multi-user installation. Validate the daemon directory,
  store, host sudo and admin-owned GC path before either cleanup. Never
  pass a user-selected GC program to sudo. Deleted generations cannot be
  rolled back directly. Referenced paths remain protected.

## Ownership and selection

- `flake.nix` wires username, home directory and stateVersion, and pins
  Home Manager `release-26.11` to `nixos-26.11` (`nixpkgs-stable`). `pkgsFor`
  uses shared config for `nixos-26.11` `pkgs` (also aliased as `pkgs-stable`)
  and `nixos-unstable` `pkgs-unstable`. Packages use stable `pkgs` (or
  `pkgs-stable`) by default, with `pkgs-unstable` reserved for explicit
  exceptions such as `lazygit`. Nixvim has its own locked nixpkgs.
  Use only approved exact versions in `permittedInsecurePackages`. Keep the
  commented noctalia/dms/quickshell/zen-browser inputs disabled.
- `home/default.nix` explicitly imports CLI, cache and selected Home Manager
  modules. Keep PATH and guarded shell loaders in `home/session.nix`.
  In Bash, preserve project prefixes, then put personal bins and the user
  profile before standard host directories via `home/session-path.bash`.
  Do not scan directories to load modules. Keep `~/.nix-profile/bin`
  in PATH. Keep `~/.bashrc` free as a native file by redirecting
  `programs.bash` output to `~/.config/nix-roam/bashrc` and appending a
  guarded loader block after `linkGeneration` without overwriting user edits.
  Keep `~/.profile` and `~/.bash_profile` managed for reliable login PATH.
  Retain the guarded zsh/fish session loaders without taking over
  native rc files or creating rc files for unused shells.
- `packages/cli-dev.nix` is the pure CLI package list. Configured CLI tools
  and operational aliases belong in `home/common.nix`. Import public Git and
  remote account settings from `home/personal.nix`. Keep the baseline free
  of desktop configuration. Do not duplicate packages, add clang beside gcc,
  or add bare Neovim beside Nixvim. Keep one Python environment where managed.
  Leave application-internal interpreters intact. Projects own their runtimes.
  Keep GCC, Make, CMake, Ninja, GDB, pkg-config and uv in the base. Retain
  C++ ROOT and Lean in `science`. Gate the ROOT alias on that selection.
  Keep full TeX Live in `latex` and test actual PDF output. Android is
  opt-in only. Do not infer selections from WSL, desktop or prior projects.
  User binaries may be absent from
  sudo's secure_path.
- Keep GNU userland and OpenSSH in the base. Expose only findmnt, flock and
  mountpoint from util-linux. The host supplies FUSE and its privileged
  helpers. See [portability](docs/portability.md). Keep `roam doctor --offline`
  free of mirror probes. Only check local SSHFS prerequisites when mnt is selected.
- `home/nixvim.nix` explicitly imports `home/nixvim/`. Preserve option, keymap,
  plugin and extra Lua ordering when moving configuration.
- `modules/registry.json` v2 defines unique names and descriptions. The optional
  group is for presentation only. Each entry
  has one corresponding `modules/<name>/home.nix` Home Manager module. JSON
  must be insensitive to indentation and field order. Nix consumes `fromJSON`,
  roam uses jq. Unknown names, invalid targets and mismatched local `host`
  fields must fail. `config.roam.selectedModules` is read-only.
- `local.<system>.json` is ignored by Git. A present file is the complete
  selection. Absence means no optional modules. Keep `roam module init/list/enable/disable`
  compatible with existing Linux files. Preserve the scenarios-v1 layout
  marker across edits. Keep migration explicit, backed up and idempotent.
  Guard upgrades from unmarked roam generations before HM's write boundary.
  Never overwrite real selections in tests. See [docs/modules.md](docs/modules.md).
- `mnt` uses direct SSHFS as the login user with startup verification. Keep
  strict host checking and non-interactive authentication. Status must identify
  SSHFS without touching the mount path or counting autofs as an SSHFS mount.

## Bootstrap and secrets

- `meta.json` single-sources username, substituters and the Cachix key. Abort
  on extraction failure. Optional homeDirectory defaults to `/home/<username>`
  in bootstrap and the flake. Git identity and remote SSH settings are independent
  personal settings. Never use CERNET/MirrorZ index sites as substituters or
  dead Git mirrors as input sources. See [docs/mirrors.md](docs/mirrors.md).
- `home/nix-cn.nix` sets `nix.package = pkgs.nix`. Apply `mkForce` to individual
  settings only. Keep flakes, connect-timeout=5 and fallback=true. Multi-user
  bootstrap sets trusted-substituters and extra-trusted-public-keys in included
  `/etc/nix/nix.custom.conf`. Do not grant blanket trusted-users. Use single-user
  nix.conf for single-user trust. Keep restricted keys out of common HM settings.
- Local bootstrap needs no Git, Python or jq before Nix. Reuse a working
  daemon without requiring systemd or sudo. Keep existing administrator
  cache lists. Only change existing daemon trust with `--configure-daemon`.
  Use the built profile for JSON verification and GNU mv.
- Require `--create-user` and interactive confirmation to create accounts.
  Require separate `--grant-admin` and `--wsl-default` flags for group and
  WSL changes. Resolve privileged tools using the host PATH. Never change
  ownership of an existing /nix or take over a pre-existing home directory.
- Capture the original user files in a private transaction before installing
  Nix or editing user settings. Seal the baseline once after building, before
  moving dotfiles. Record installation only after activation. Keep snapshots
  outside the checkout and store. Never follow saved symlinks or treat legacy
  backup candidates as originals. Adoption is explicit and idempotent. See
  [backup](docs/backup.md). If initial staging survives publication, verify
  the baseline, index and all remaining objects before finishing under the
  lock. Never recapture current files to replace the original baseline.
- Resolve restore targets from the fixed local allowlist. Only restore
  ordinary files and the matching local selection. Require explicit per-file
  authorization for replacements. Never overwrite managed paths or links.
  Verify the safety snapshot before writing. Hold the shared writer lock and
  keep pending restores resumable. Preview and list must not write.
  Only reuse [empty archive directories](docs/host-safety.md#中断后的事务判断)
  with exact names, ownership, private mode and no entries including hidden
  files. Preserve unresolved transactions and report their categories without
  printing untrusted names or modifying state.
- Keep [uninstall](docs/uninstall.md) scoped to a verified nix-roam
  generation and its matching profile entry. Require a checked snapshot
  before detaching. Preserve other profiles, numbered generations, native
  edits and backups. Keep recovery available from the checkout even after
  roam leaves PATH. Never exercise removal against the real HOME.
- Keep [host file guards and the write inventory](docs/host-safety.md) and
  the isolated change audit aligned with each write. Keep `doctor --safety`
  read-only without a log, writer lock, Nix, network or repository requirement.
  Check mount status from the mount table only. Use private unique logs.
  Keep tokens out of logs, backups and path flake inputs. Verify existing
  destinations before appending. Never chmod an existing mount point.
- Use the lifecycle writer lock for profile changes, configuration writes,
  updates, all prune deletions, actual GC and SSHFS startup. Keep
  previews, mount status and stop available. Never reclaim a stale lock automatically.
- Keep logging under the state directory and preserve backup and symlink guards.
  Install a missing Home Manager CLI from the locked home configuration.
  Build the activation package before moving dotfiles. On failure only restore
  this run's backups to unoccupied paths. After a successful switch leave the
  generation in place even if the login check fails. See [troubleshooting](docs/troubleshooting.md).
  Load `bootstrap/user.sh` and `bootstrap/nix.sh` after checkout discovery.
  Sourcing either library must only define functions. Keep `run_as_root` and
  `su_root` as top-level multiline bodies in `bootstrap/user.sh` for tests.
  Tokens live outside Git and the store in 0600 `~/.config/nix/github-access-tokens.conf`
  via optional `!include`. Read tokens through stdin and never log them.
  See [docs/bootstrap.md](docs/bootstrap.md).
- npm registry stays a session variable. Set `NPM_CONFIG_PREFIX` and prepare
  `~/.npm-global` only in the optional `node` module so external managers like
  `nvm` do not conflict when `node` is unselected. Keep `~/.npm-global/bin` in
  PATH, keep the `npmr` alias, and leave user .npmrc writable. Project overrides
  require `--registry` or unsetting NPM_CONFIG_REGISTRY. This does not configure
  sudo npm.

## Style, tests and delivery

- Use `nix fmt <edited-files>` (nixpkgs-fmt), 2-space indentation and used
  parameters plus `...`. Mixed English/Chinese comments are fine. Keep useful
  disabled choices and move long history into docs.
- Keep Bash 3.2 compatibility. Retain sourceable BASH_SOURCE guards in
  `packages/roam.sh` and `.githooks/pre-push`. The package pins the command
  library store path. Tools come from the CLI profile or bootstrap, without
  runtimeInputs. Test stubs use $BASH shebangs. Completion tests require
  bashInteractive.
- Run `bash tests/run-all.sh` and `nix flake check`. The latter uses
  `lib/checks.nix` to check
  input-method-defaults, selection-metadata, shellcheck-scripts and
  roam-unit-tests, including every command library file.
- `tests/suite.sh` holds the only plan of offline test scripts, one
  `group script` line each in run order. `tests/run-all.sh` and the
  `tests/roam-functions.sh` compat entry both dispatch through it.
  Register new offline scripts there and in the expectations pinned in
  `tests/scheduler.sh`. Never discover tests by scanning `tests/` or
  derive script paths from arguments. `--group` and `--timings` are
  development shortcuts; a validation pass needs the default full run.
  Keep `--list` and `--help` read-only.
- `tests/run-all.sh` includes backup, restore, uninstall and host safety fixtures. The optional
  `bash tests/lifecycle.sh` uses a Git HEAD archive, isolated HOME and store
  overlay, read-only host, cached dependencies and no network. Cache the
  locked test-only zsh, fish and jq as described in [host safety](docs/host-safety.md).
  Never fall back to activation in the real HOME.
- CI evaluates both default Linux outputs and builds x86_64. The separate
  `bash tests/linux-matrix.sh --build` integration test uses an isolated Git
  HEAD snapshot, tests the default profile in isolation via `tests/profile-tools.sh`,
  checks negative selections and each module, and builds the
  full x86_64 combination.
- The opt-in pre-push hook concurrently evaluates the two default Linux outputs
  of each required commit from stdin. Pin git+file to the supplied SHA, peel
  annotated tags, deduplicate and check all snapshots before returning failure.
  Never substitute HEAD, the index, working-tree changes or local selections.
  EVAL_SKIP_RE only skips docs/tests/bootstrap/.github/.githooks and root
  README/AGENTS/LICENSE/.gitignore. Unknown paths require eval. Tests audit
  Nix references into skipped paths except the tests check. Bypass once with
  `--no-verify`.
- Parse Nix edits, evaluate affected options and derivations, then build native
  targets. Distinguish evaluation, build and activation, especially for ARM
  and real desktop sessions. Check docs for links, consistency, stale references
  and `git diff --check`.
- Record each completed pass with host, validation and remaining boundaries
  in docs/VALIDATION.md. Commit reliable verified passes directly. Leave risky
  or pending work uncommitted and report it. Do not push automatically.
- Gitee is origin and GitHub is optional github. Inspect remotes before pushing.
  Never force or delete remote refs in sync. Workflow changes require local
  credentials to both remotes. Use nix-roam URLs and preserve old-clone
  recognition. See [.github/SYNC.md](.github/SYNC.md).
