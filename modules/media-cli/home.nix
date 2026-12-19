{ pkgs, pkgs-stable, ... }:
{
  imports = [ ./ffmpeg.nix ];
  home.packages = with pkgs; [
    pkgs-stable.mpv
    yt-dlp
  ];
}
