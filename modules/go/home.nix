{ pkgs-stable, ... }:
{
  home.packages = [
    pkgs-stable.go
    pkgs-stable.gopls
    pkgs-stable.delve
    pkgs-stable.go-tools
  ];
}
