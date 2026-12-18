{ pkgs, pkgs-stable, ... }:
{
  home.packages = with pkgs; [
    pkgs-stable.mihomo
    pkgs-stable.clash-verge-rev
    pkgs-stable.clash-nyanpasu
    pkgs-stable.sing-box
    pkgs-stable.v2rayn
    pkgs-stable.proxypin
  ];
}
