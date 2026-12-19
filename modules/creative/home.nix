{ pkgs, pkgs-stable, ... }:
{
  imports = [ ../media-cli/ffmpeg.nix ];
  home.packages = with pkgs; [
    pkgs-stable.gimp
    pkgs-stable.inkscape
    pkgs-stable.krita
    pkgs-stable.pinta
    pkgs-stable.digikam
    pkgs-stable.darktable
    pkgs-stable.blender

    # 录屏
    obs-studio
  ];
}
