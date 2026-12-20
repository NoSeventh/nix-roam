#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
# shellcheck disable=SC2034
cmd_switch() (
  local target u
  repo_check
  u="$(meta_username)"
  [ "$(id -un)" = "$u" ] \
    || die "当前用户是 $(id -un)，不是 $u；拒绝切换（本地用户名在 meta.json 单点定义）"
  target="$(standalone_target)"
  command -v nh >/dev/null 2>&1 \
    || die "未找到 nh（standalone 侧由 packages/cli-dev.nix 提供；首次进入闭包前可先 home-manager switch --flake path:./.#${target} 自举一次）"
  # nh 4.4.2 把裸 .#attr 解析成 packages.<system>.<attr> 简写而非 homeConfigurations
  # 属性，须用 --configuration 显式点名 + 位置参数传 flake（nh 上游 master 已改，
  # 以锁定 nixpkgs 的实际行为为准）。path:./. 引用 = 含本机 local 选配的视图。
  life_init "$target"
  life_lock
  life_check_inputs
  run_logged switch nh home switch --diff always --configuration "$target" path:./. "$@"
)
