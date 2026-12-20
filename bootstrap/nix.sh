#!/usr/bin/env bash
# 仅定义函数。预检只调用 detect_install_mode，不验证 sudo 或运行安装器。
detect_install_mode() {
  local mode="${NIX_INSTALL_MODE:-auto}"
  case "$mode" in
    auto|multi|single) ;;
    *) echo "错误：NIX_INSTALL_MODE 仅支持 multi / single / auto。" >&2; exit 1 ;;
  esac
  if [ "$mode" = auto ]; then
    if [ -S /nix/var/nix/daemon-socket/socket ]; then
      mode=multi
    elif have nix; then
      if [ -d /nix/store ] && [ ! -w /nix/store ]; then mode=multi; else mode=single; fi
    elif [ -e /nix ] || [ -L /nix ]; then
      mode=single
    elif [ -d /run/systemd/system ] && host_has sudo; then
      mode=auto
    else
      mode=single
    fi
  fi
  printf '%s\n' "$mode"
}

# 两种安装器要求不同。已有安装只在正式引导时实际连接 store。
check_install_requirements() {
  local mode="$1" cmd entry
  if have nix; then return 0; fi
  if [ -d /nix/store ] || [ -S /nix/var/nix/daemon-socket/socket ]; then
    echo '错误：发现已有 Nix store 或 daemon，但没有可执行的 nix。请先恢复 Nix 的 PATH，避免重复安装。' >&2
    return 1
  fi
  # Only a deliberately prepared empty directory can be reused. Check
  # dotfiles as well, including dangling links, without invoking find.
  if [ -e /nix ] || [ -L /nix ]; then
    if [ -L /nix ] || [ ! -d /nix ] || [ ! -O /nix ] ||
       [ ! -r /nix ] || [ ! -w /nix ] || [ ! -x /nix ] || [ "$mode" = multi ]; then
      echo '错误：不会接管现有 /nix。单用户新装仅接受归当前用户所有的可写空目录。' >&2
      return 1
    fi
    for entry in /nix/* /nix/.[!.]* /nix/..?*; do
      if [ -e "$entry" ] || [ -L "$entry" ]; then
        echo '错误：现有 /nix 非空，请管理员核对，无自动修改。' >&2
        return 1
      fi
    done
  fi
  for cmd in curl sh; do
    have "$cmd" || { echo "错误：安装 Nix 需要 $cmd。" >&2; return 1; }
  done
  if [ "$mode" = multi ] && { [ ! -d /run/systemd/system ] || ! host_has sudo; }; then
    echo '错误：全新 multi 安装需要 systemd 和 sudo。' >&2
    return 1
  fi
  if [ "$mode" = single ]; then
    have tar || { echo '错误：单用户安装器需要 tar 和 xz 解压支持。' >&2; return 1; }
    if [ ! -w /nix ] && ! host_has sudo && { ! host_has su || [ ! -t 0 ]; }; then
      echo '错误：请先由管理员准备可写的 /nix，或在有提权能力的终端运行。' >&2
      return 1
    fi
  fi
}

confirm_install_mode() {
  local mode="$1"
  REUSE_NIX=false
  if have nix; then
    REUSE_NIX=true
    # 老版本命令名为 store ping。
    if ! nix --extra-experimental-features nix-command store info >/dev/null 2>&1 &&
       ! nix --extra-experimental-features nix-command store ping >/dev/null; then
      echo '错误：已有 Nix 无法连接 store。请核对安装模式或启动现有 daemon。' >&2
      return 1
    fi
  fi
  check_install_requirements "$mode"
  if [ "$mode" = auto ]; then
    if host_sudo -v 2>/dev/null; then
      mode=multi
    else
      mode=single
      check_install_requirements "$mode"
    fi
  fi
  NIX_INSTALL_MODE="$mode"
  NIX_CONF="$HOME/.config/nix/nix.conf"
  GITHUB_TOKEN_CONF="$HOME/.config/nix/github-access-tokens.conf"
  log "目标 $FLAKE_TARGET，安装模式 $NIX_INSTALL_MODE"
}

# 单用户安装器与后续构建共用 meta.json 的镜像和公钥。
single_user_cache() {
  export NIX_CONFIG="substituters = $TRUSTED_SUBSTITUTERS
extra-trusted-public-keys = $CACHIX_PUBLIC_KEY
connect-timeout = 5"
}

install_nix() {
  local f
  log "1/7 安装 Nix（${NIX_INSTALL_MODE}-user）"
  if have nix; then
    echo "    nix 已安装，跳过"
  else
    if [ "$NIX_INSTALL_MODE" = "single" ]; then
      if [ ! -d /nix ]; then
        # mkdir must succeed before chown. No takeover of existing paths.
        # shellcheck disable=SC2016  # $1 由宿主 sh 读取数字 UID。
        if ! run_as_root sh -c 'PATH=/usr/sbin:/usr/bin:/sbin:/bin; mkdir -m 0755 /nix && chown "$1" /nix' sh "$EUID" || [ ! -w /nix ]; then
          echo '错误：创建 /nix 失败，请联系管理员准备归当前用户所有的空目录。' >&2
          exit 1
        fi
      fi
      single_user_cache
      curl -fsSL https://nixos.org/nix/install | sh -s -- --no-daemon
      # 单用户安装后加载 nix 环境
      # shellcheck disable=SC1091  # 运行时才存在的已知 nix profile 路径，静态检查无法跟随
      [ -f "$HOME/.nix-profile/etc/profile.d/nix.sh" ] && . "$HOME/.nix-profile/etc/profile.d/nix.sh"
    else
      (export PATH; PATH="$(bootstrap_host_path)"; command curl -fsSL https://install.determinate.systems/nix | command sh -s -- install)
      # 加载 nix 环境变量（多用户优先，单用户兜底）
      for f in \
        /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh \
        "$HOME/.nix-profile/etc/profile.d/nix.sh"; do
        # shellcheck disable=SC1090  # 动态加载已知 nix profile 路径
        [ -f "$f" ] && . "$f" && break
      done
    fi
  fi
  have nix || { echo "错误：nix 仍不可用。请打开新 shell 让 nix 进 PATH 后重试。" >&2; exit 1; }
}

configure_cache() {
  local NIX_CUSTOM_CONF NIX_SYSTEM_CONF trust
  log "2/7 配置国内镜像（${NIX_INSTALL_MODE}-user）"
  if [ "$NIX_INSTALL_MODE" = "multi" ]; then
    NIX_CUSTOM_CONF="/etc/nix/nix.custom.conf"
    NIX_SYSTEM_CONF="/etc/nix/nix.conf"
    trust="trusted-substituters = $TRUSTED_SUBSTITUTERS"
    if grep -Fqx -e "$trust" -e "extra-$trust" "$NIX_CUSTOM_CONF" 2>/dev/null &&
       grep -Fqx "extra-trusted-public-keys = $CACHIX_PUBLIC_KEY" "$NIX_CUSTOM_CONF" 2>/dev/null &&
       grep -Eq '^!include[[:space:]]+(nix\.custom\.conf|/etc/nix/nix\.custom\.conf)$' "$NIX_SYSTEM_CONF" 2>/dev/null; then
      echo '    daemon 已配置镜像与公钥，跳过'
      return 0
    fi
    if [ "$REUSE_NIX" = true ] && [ "$CONFIGURE_DAEMON" = false ]; then
      echo '    复用已有 daemon 的信任设置。需要补充系统缓存信任时显式传 --configure-daemon。'
      return 0
    fi
    if [ -L /etc/nix ] || [ -L "$NIX_CUSTOM_CONF" ] || [ -L "$NIX_SYSTEM_CONF" ]; then
      echo '错误：系统 Nix 配置路径包含符号链接，请管理员手动配置。' >&2
      return 1
    fi
    if [ "$REUSE_NIX" = true ] && { ! host_has sudo || ! host_sudo -v 2>/dev/null; }; then
      echo '    无 sudo 权限，复用已有 daemon 的信任设置。自定义镜像可能被忽略，请联系管理员核对。' >&2
      return 0
    fi
    if ! host_sudo grep -Fqx -e "$trust" -e "extra-$trust" "$NIX_CUSTOM_CONF" 2>/dev/null; then
      host_sudo mkdir -p /etc/nix
      # 保留管理员的列表。已有设置时用 Nix 的 extra- 语法追加。
      if host_sudo grep -Eq '^[[:space:]]*(extra-)?trusted-substituters[[:space:]]*=' "$NIX_SYSTEM_CONF" "$NIX_CUSTOM_CONF" 2>/dev/null; then
        trust="extra-$trust"
      fi
      printf '\n%s\n' "$trust" | host_sudo tee -a "$NIX_CUSTOM_CONF" > /dev/null
      echo "    已写入 $NIX_CUSTOM_CONF"
    fi
    if ! host_sudo grep -Fq "$CACHIX_PUBLIC_KEY" "$NIX_CUSTOM_CONF"; then
      printf 'extra-trusted-public-keys = %s\n' "$CACHIX_PUBLIC_KEY" | host_sudo tee -a "$NIX_CUSTOM_CONF" > /dev/null
    fi
    if [ ! -f "$NIX_SYSTEM_CONF" ] || ! host_sudo grep -Eq '^!include[[:space:]]+(nix\.custom\.conf|/etc/nix/nix\.custom\.conf)$' "$NIX_SYSTEM_CONF"; then
      printf '\n!include nix.custom.conf\n' | host_sudo tee -a "$NIX_SYSTEM_CONF" > /dev/null
      echo "    已让 $NIX_SYSTEM_CONF 加载 nix.custom.conf"
    fi
  else
    mkdir -p "$(dirname "$NIX_CONF")"
    if [ -L "$NIX_CONF" ]; then
      echo "    $NIX_CONF 已是 Home Manager 托管 symlink，跳过（nix-cn.nix 管理同一镜像列表）"
    else
      if [ -f "$NIX_CONF" ] && grep -q '^substituters' "$NIX_CONF"; then
        echo "    用户级 substituters 已配置，跳过"
      else
        echo "substituters = $TRUSTED_SUBSTITUTERS" >> "$NIX_CONF"
        echo "    已写入用户级 substituters（$NIX_CONF）"
      fi
      # 单用户无 daemon，公钥写在用户级 nix.conf 里直接生效（不会触发受限设置警告）
      if ! grep -Fq "$CACHIX_PUBLIC_KEY" "$NIX_CONF" 2>/dev/null; then
        echo "extra-trusted-public-keys = $CACHIX_PUBLIC_KEY" >> "$NIX_CONF"
        echo "    已写入社区缓存公钥（$NIX_CONF）"
      fi
    fi
    single_user_cache
  fi
}

configure_github_token() {
  local GITHUB_TOKEN TOKEN_INCLUDE
  log "3/7 配置 GitHub token（缓解 API 限流）"
  mkdir -p "$(dirname "$NIX_CONF")"
  if [ -t 0 ]; then
    read -r -s -p "    粘贴新 GitHub token（回车确认，留空沿用旧值）: " GITHUB_TOKEN
    echo
    if [ -n "$GITHUB_TOKEN" ]; then
      if [[ "$GITHUB_TOKEN" =~ [[:space:]] ]]; then
        echo "错误：GitHub token 不应包含空白字符。" >&2
        exit 1
      fi
      install -m 600 /dev/null "$GITHUB_TOKEN_CONF"
      printf 'access-tokens = github.com=%s\n' "$GITHUB_TOKEN" > "$GITHUB_TOKEN_CONF"
      unset GITHUB_TOKEN
      echo "    已安全写入 $GITHUB_TOKEN_CONF（权限 0600）"
    elif [ -s "$GITHUB_TOKEN_CONF" ]; then
      echo "    未输入新 token，继续沿用旧值"
    else
      echo "    未输入 token，当前保持未配置"
    fi
  else
    echo "    当前非交互终端，保留现有 token 配置"
  fi

  TOKEN_INCLUDE="!include $GITHUB_TOKEN_CONF"
  if [ -L "$NIX_CONF" ]; then
    echo "    $NIX_CONF 已是 Home Manager 托管 symlink，跳过追加 token include"
  elif ! grep -Fqx "$TOKEN_INCLUDE" "$NIX_CONF" 2>/dev/null; then
    printf '%s\n' "$TOKEN_INCLUDE" >> "$NIX_CONF"
  fi
}

enable_flakes() {
  log "4/7 永久开启 flakes"
  mkdir -p "$(dirname "$NIX_CONF")"
  if [ -L "$NIX_CONF" ]; then
    echo "    $NIX_CONF 已是 Home Manager 托管 symlink，跳过（nix-cn.nix 已开启 flakes）"
  elif [ -f "$NIX_CONF" ] && grep -q '^experimental-features' "$NIX_CONF"; then
    echo "    已开启：$(grep '^experimental-features' "$NIX_CONF")"
  else
    echo "experimental-features = nix-command flakes" >> "$NIX_CONF"
    echo "    已写入 experimental-features = nix-command flakes"
  fi
}
