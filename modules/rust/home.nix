{ pkgs-stable, ... }:
{
  home.packages = [
    pkgs-stable.rustc
    pkgs-stable.cargo
  ];
}
