{ pkgs, pkgs-stable, ... }:
{
  home.packages = with pkgs; [
    pkgs-stable.pandoc
    typst
    tinymist
    typstyle
  ];
}
