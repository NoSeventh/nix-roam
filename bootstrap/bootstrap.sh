#!/usr/bin/env bash
# Local and raw/master entry. Only installation may fetch a checkout.
set -euo pipefail

case "${1:-}" in
  -h|--help)
    echo '用法：bash bootstrap/bootstrap.sh [--check] [--configure-daemon] [--create-user [--grant-admin] [--wsl-default]] [x86_64-linux|aarch64-linux]'
    echo '  --check  仅在本地检查环境，不下载、不提权、不写文件。'
    echo '  --create-user  交互创建缺失的目标账号。--grant-admin 加入管理组，--wsl-default 设置 WSL 默认账号。'
    echo '  --configure-daemon  允许为已有多用户 Nix 补充系统缓存信任。'
    echo '  默认按本机架构安装并首次激活。安装模式可用 NIX_INSTALL_MODE=auto|single|multi 指定。'
    exit 0 ;;
esac
if [ "$(uname -s)" != Linux ] || [ -e /etc/NIXOS ]; then
  echo "错误：主线仅支持普通 Linux 和 WSL2，旧版配置见 archive/multi-platform。" >&2
  exit 1
fi

root=''
if [ -n "${BASH_SOURCE[0]:-}" ]; then
  root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fi
if [ -n "$root" ] && [ -f "$root/flake.nix" ] && [ -f "$root/bootstrap/linux.sh" ]; then
  exec bash "$root/bootstrap/linux.sh" "$@"
fi

# Remote entry. Do not fetch code for a read-only check or a usage error.
target=''
for arg in "$@"; do
  [ -z "$target" ] || { echo '错误：架构应为最后一个参数。' >&2; exit 2; }
  case "$arg" in
    --check) echo '错误：请先克隆仓库，再在仓库内运行 bash bootstrap/bootstrap.sh --check。' >&2; exit 1 ;;
    --create-user|--grant-admin|--wsl-default|--configure-daemon) ;;
    x86_64-linux|aarch64-linux) target="$arg" ;;
    *) echo "错误：未知参数 $arg，请用 --help 查看用法。" >&2; exit 2 ;;
  esac
done

CLONE_DIR="${CLONE_DIR:-$HOME/nix-roam}"
if [ -d "$CLONE_DIR/.git" ] && git -C "$CLONE_DIR" config --get remote.origin.url 2>/dev/null | grep -qE 'nixos-niri-noctalia|nix-roam'; then
  echo "复用已有仓库 $CLONE_DIR（不会自动更新）"
elif [ -e "$CLONE_DIR" ] || [ -L "$CLONE_DIR" ]; then
  echo "错误：$CLONE_DIR 已存在且不是本仓库克隆。请用 CLONE_DIR 指定其他位置。" >&2
  exit 1
elif command -v git >/dev/null 2>&1; then
  git clone https://gitee.com/qihaoxu/nix-roam.git "$CLONE_DIR"
elif command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
  echo '无 git，改用 Gitee 压缩包获取仓库'
  mkdir -p "$CLONE_DIR"
  curl -fsSL https://gitee.com/qihaoxu/nix-roam/repository/archive/master.tar.gz \
    | tar -xz -C "$CLONE_DIR" --strip-components=1
else
  echo '错误：仓库外运行需要 git 或 curl 和 tar。' >&2
  exit 1
fi
exec bash "$CLONE_DIR/bootstrap/linux.sh" "$@"
