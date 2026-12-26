# 只放"无需 HM 托管 dotfile 的纯命令行工具"。
# 需要 dotfile 配置的见 home/default.nix 显式导入的模块。
{ pkgs, pkgs-stable, pkgs-unstable, ... }:

with pkgs; [
  # 用户空间基础命令。只暴露挂载探测与锁工具，su、mount 等仍由宿主提供。
  pkgs-stable.coreutils
  pkgs-stable.findutils
  pkgs-stable.gnugrep
  pkgs-stable.gnused
  pkgs-stable.gawk
  pkgs-stable.diffutils
  pkgs-stable.gnutar
  pkgs-stable.gzip
  pkgs-stable.xz
  pkgs-stable.unzip
  pkgs-stable.zip
  pkgs-stable.openssh
  (pkgs-stable.runCommand "roam-mount-tools" { } ''
    mkdir -p "$out/bin"
    for cmd in findmnt flock mountpoint; do
      src="${lib.getBin pkgs-stable.util-linux}/bin/$cmd"
      test -x "$src"
      ln -s "$src" "$out/bin/$cmd"
    done
  '')

  # --- 现代基础 CLI ---
  pkgs-stable.ripgrep
  pkgs-stable.fd
  sd
  pkgs-stable.dust
  pkgs-stable.procs
  bottom
  pkgs-stable.btop
  pkgs-stable.tree
  pkgs-stable.tre-command
  pkgs-stable.tealdeer
  pkgs-stable.glow
  pkgs-stable.bat
  gh
  pkgs-unstable.lazygit

  # --- 文件 / 会话 ---
  pkgs-stable.nnn
  pkgs-stable.yazi
  pkgs-stable.eza
  zellij
  pkgs-stable.tmux
  pkgs-stable.cmatrix
  pkgs-stable.sl
  pkgs-stable.asciiquarium
  pkgs-stable.oneko

  # --- 开发工具链（稳定通道） ---
  # 注意：只保留 gcc 作为 C/C++ 工具链。不要同时放 gcc + clang ——
  # 两者的 wrapper 都提供 bin/ld，在同一个 home-manager profile 的 buildEnv 里会
  # 产生路径冲突。需要 clang 时用项目开发环境或发行版包。
  pkgs-stable.gcc
  pkgs-stable.gnumake
  pkgs-stable.cmake
  pkgs-stable.ninja
  pkgs-stable.gdb
  pkgs-stable.pkg-config
  # 项目运行时交给 uv、开发环境或原生发行版。
  pkgs-stable.uv
  pkgs-stable.jq

  # --- 本仓库自有工具 ---
  (pkgs.callPackage ./roam.nix { })

  # --- Nix 工具 ---
  nh
  nil
  nixpkgs-fmt

  # --- 网络工具 ---
  pkgs-stable.sshfs
  pkgs-stable.wget
  pkgs-stable.curl
  pkgs-stable.aria2

  bubblewrap
]
