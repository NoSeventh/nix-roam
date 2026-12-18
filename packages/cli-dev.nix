# 只放"无需 HM 托管 dotfile 的纯命令行工具"。
# 需要 dotfile 配置的（git/bash/starship/helix/ssh/nixvim/fastfetch）见 home/common.nix。
{ pkgs, pkgs-stable, ... }:

with pkgs; [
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
  lazygit

  # --- 文件 / 会话 ---
  pkgs-stable.nnn
  pkgs-stable.yazi
  pkgs-stable.eza
  zellij
  pkgs-stable.tmux
  pkgs-stable.mpv
  pkgs-stable.ffmpeg
  pkgs-stable.pandoc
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
  # autotools 家族 + bison/flex + gettext（2026-10-07 补齐）：手边 autoreconf /
  # 构建 ./configure 类源码树即取即用；跨平台可构建，无 buildEnv 冲突。
  # 项目需锁定特定版本时仍走各自的 nix-shell，不放全局。
  pkgs-stable.autoconf
  pkgs-stable.automake
  pkgs-stable.libtool
  pkgs-stable.m4
  pkgs-stable.bison
  pkgs-stable.flex
  pkgs-stable.gettext
  pkgs-stable.rustc
  pkgs-stable.cargo
  pkgs-stable.go
  pkgs-stable.gopls
  pkgs-stable.delve
  pkgs-stable.go-tools
  # 项目运行时交给 uv、开发环境或原生发行版。
  pkgs-stable.uv
  pkgs-stable.jq
  opencode
  pi-coding-agent

  # --- 本仓库自有工具 ---
  (pkgs.callPackage ./roam.nix { })

  # --- Nix 工具 ---
  nh
  nil
  nixpkgs-fmt

  # --- 排版（便携 CLI） ---
  typst
  tinymist
  typstyle

  # --- AI 开发辅助 CLI ---
  codegraph
  rtk
  python3Packages.huggingface-hub

  # --- 小众 / 网络 CLI ---
  yt-dlp
  pkgs-stable.sshfs
  pkgs-stable.wget
  pkgs-stable.curl
  pkgs-stable.aria2

  bubblewrap
  pkgs-stable.valgrind
  pkgs-stable.root
  pkgs-stable.lean4
]
