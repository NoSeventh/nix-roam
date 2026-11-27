{ pkgs
, pkgs-stable
, ...
}:
{

  # imports = [
  #   inputs.dms.nixosModules.default
  # ];
  # niri设置
  programs.niri.enable = true;
  programs.hyprland.enable = true;
  programs.sway.enable = true;
  # Dux Shell：DankMaterialShell 改名后的后继（nixpkgs unstable 2026-10-20 起 dms-shell → dux-shell，
  # 模块同步改名 programs.dms-shell → programs.dux-shell，选项结构不变）。niri 会话的 shell 由它经 systemd 自启
  programs.dux-shell = {
    enable = true;
    # quickshell.package = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.quickshell;
    systemd.enable = true;
    # enableSystemMonitoring 已被 nixpkgs 移除（mkRemovedOptionModule，内置无需额外依赖）
    # enableDynamicTheming / enableAudioWavelength 同理移除（matugen / cava 已入默认环境）
    # enableVPN 亦移除（网络后端由 DMS 运行时自检）
  };

  # Noctalia v5：Quickshell 版 noctalia-shell 已于 nixpkgs unstable 2026-10-22 移除（不再维护），
  # v5 是原生 Wayland shell（二进制名 noctalia），自带 NixOS 模块。这里只装包、不开 systemd 服务——
  # 上游首选合成器自启，且 niri 会话已有 Dux Shell；Hyprland 回退会话由 hyprland.conf 的 exec-once 启动
  programs.noctalia.enable = true;

  environment.systemPackages = with pkgs; [
    # --- 终端仿真器 ---
    pkgs-stable.ghostty
    pkgs-stable.alacritty
    pkgs-stable.wezterm
    pkgs-stable.alacritty-theme

    # --- 输入法/启动器 ---
    pkgs-stable.fuzzel

    # --- 自定义 shell（需要最新版本）---
    quickshell
    dux-shell
    dux-search

    # --- Wayland 相关 ---
    pkgs-stable.xwayland-satellite
    pkgs-stable.xsettingsd

    # --- 主题 ---
    pkgs-stable.bibata-cursors
    # inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default
    # inputs.dms.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  environment.variables = {
    XCURSOR_THEME = "Bibata-Modern-Ice";
    XCURSOR_SIZE = "24";
    QT_AUTO_SCREEN_SCALE_FACTOR = "1";
  };
}
