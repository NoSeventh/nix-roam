{ pkgs, pkgs-stable, ... }:
{
  imports = [ ../media-cli/home.nix ];
  home.packages = with pkgs; [
    # --- 1. 媒体播放器 ---
    pkgs-stable.vlc
    pkgs-stable.mpd
    pkgs-stable.amberol
    pkgs-stable.audacious
    pkgs-stable.psst
    kew
    go-musicfox
    ncmpcpp
    termusic

    # --- 2. 下载与娱乐 ---
    pkgs-stable.qbittorrent
    bilibili-tui
    piliplus
  ];
}
